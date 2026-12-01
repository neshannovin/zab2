import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

/// ------------------------------------------------------------------------
/// Online class configuration.
/// Signaling uses a free public MQTT broker; media flows peer-to-peer (WebRTC)
/// directly between devices, so video/audio quality does not depend on a server.
/// For production you can point [brokers] to your own MQTT server and add your
/// own TURN server in [iceServers].
/// ------------------------------------------------------------------------
class ClassConfig {
  static const brokers = <String>['broker.emqx.io', 'broker.hivemq.com', 'test.mosquitto.org'];
  static const port = 1883;
  /// Change this key to create a private namespace for your school.
  static const classKey = 'k9yq7m';
  static const topicRoot = 'shavix/v2/$classKey';
  static const maxPeers = 12;
  static final Map<String, dynamic> iceServers = {
    'iceServers': [
      {
        'urls': ['stun:stun.l.google.com:19302', 'stun:stun1.l.google.com:19302']
      },
      {'urls': 'stun:stun.cloudflare.com:3478'},
      {
        'urls': ['turn:openrelay.metered.ca:80', 'turn:openrelay.metered.ca:443', 'turn:openrelay.metered.ca:443?transport=tcp'],
        'username': 'openrelayproject',
        'credential': 'openrelayproject'
      },
    ],
    'sdpSemantics': 'unified-plan',
  };
}

String randomId([int n = 10]) {
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final r = Random.secure();
  return List.generate(n, (_) => chars[r.nextInt(chars.length)]).join();
}

String sanitizeRoom(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9\-]'), '');

/// One short-lived MQTT connection (used for announcements and lobby status).
class Mq {
  MqttServerClient? client;
  final String id = 'shx_${randomId(12)}';

  Future<bool> connect({String? willTopic, String? willMsg}) async {
    for (final host in ClassConfig.brokers) {
      final c = MqttServerClient.withPort(host, id, ClassConfig.port);
      c.keepAlivePeriod = 20;
      c.connectTimeoutPeriod = 6000;
      c.logging(on: false);
      c.setProtocolV311();
      c.autoReconnect = true;
      var msg = MqttConnectMessage().withClientIdentifier(id).startClean();
      if (willTopic != null && willMsg != null) {
        msg = msg.withWillTopic(willTopic).withWillMessage(willMsg).withWillQos(MqttQos.atMostOnce);
      }
      c.connectionMessage = msg;
      try {
        await c.connect();
        if (c.connectionStatus?.state == MqttConnectionState.connected) {
          client = c;
          return true;
        }
      } catch (_) {
        try {
          c.disconnect();
        } catch (_) {}
      }
    }
    return false;
  }

  void publish(String topic, Map<String, dynamic> data, {bool retain = false}) {
    final c = client;
    if (c == null) return;
    final b = MqttClientPayloadBuilder();
    b.addUTF8String(jsonEncode(data));
    try {
      c.publishMessage(topic, MqttQos.atLeastOnce, b.payload!, retain: retain);
    } catch (_) {}
  }

  StreamSubscription? listen(void Function(String topic, Map<String, dynamic> data) f) {
    final c = client;
    if (c == null || c.updates == null) return null;
    return c.updates!.listen((List<MqttReceivedMessage<MqttMessage?>>? list) {
      if (list == null) return;
      for (final m in list) {
        final p = m.payload;
        if (p is! MqttPublishMessage) continue;
        try {
          final dynamic raw = p.payload.message;
          final s = utf8.decode(List<int>.from(raw as Iterable));
          final d = jsonDecode(s);
          if (d is Map<String, dynamic>) f(m.topic, d);
        } catch (_) {}
      }
    });
  }

  void subscribe(String topic) => client?.subscribe(topic, MqttQos.atLeastOnce);

  /// Waits until outgoing messages are flushed (bigger payloads need longer).
  Future<void> settle([int bytes = 0]) => Future.delayed(Duration(milliseconds: 1200 + bytes ~/ 200));

  void close() {
    try {
      client?.disconnect();
    } catch (_) {}
    client = null;
  }
}

/// Class announcement (retained message): next session time + note from the teacher.
class Notice {
  static String topic(String room) => '${ClassConfig.topicRoot}/notice/$room';

  static Future<Map<String, dynamic>?> fetch(String room) async {
    final mq = Mq();
    if (!await mq.connect()) return null;
    final done = Completer<Map<String, dynamic>?>();
    final sub = mq.listen((t, d) {
      if (!done.isCompleted) done.complete(d);
    });
    mq.subscribe(topic(room));
    final res = await done.future.timeout(const Duration(seconds: 5), onTimeout: () => null);
    await sub?.cancel();
    mq.close();
    return res;
  }

  static Future<bool> post(String room, String text) async {
    final mq = Mq();
    if (!await mq.connect()) return false;
    mq.publish(topic(room), {'text': text, 'at': DateTime.now().millisecondsSinceEpoch}, retain: true);
    await Future.delayed(const Duration(milliseconds: 1200));
    mq.close();
    return true;
  }
}

class Peer {
  final String id;
  String name;
  String role;
  RTCPeerConnection? pc;
  final RTCVideoRenderer renderer = RTCVideoRenderer();
  MediaStream? stream;
  bool mic = true, cam = true, hand = false;
  bool remoteSet = false;
  final pending = <RTCIceCandidate>[];
  String state = 'connecting';
  Peer(this.id, this.name, this.role);
  bool get isTeacher => role == 'teacher';
}

class ChatMsg {
  final String name, text, role;
  final bool mine;
  final DateTime at;
  ChatMsg(this.name, this.text, this.role, this.mine) : at = DateTime.now();
}

/// A live class session (mesh WebRTC: every participant connects to every other).
class ClassSession extends ChangeNotifier {
  final String room;
  final String name;
  final bool teacher;
  final String myId = randomId();
  final Mq mq = Mq();
  StreamSubscription? _sub;

  MediaStream? local;
  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final Map<String, Peer> peers = {};
  final List<ChatMsg> chat = [];
  int unread = 0;
  bool mic = true, cam = true, speaker = true, hand = false;
  bool locked = false;
  String status = 'در حال آماده‌سازی دوربین و میکروفون...';
  bool connected = false;
  bool ended = false;
  String? endedReason;
  bool _disposed = false;
  Timer? _ping;

  ClassSession({required String room, required this.name, required this.teacher}) : room = sanitizeRoom(room);

  String get base => '${ClassConfig.topicRoot}/room/$room';
  String get role => teacher ? 'teacher' : 'student';
  bool get teacherPresent => teacher || peers.values.any((p) => p.isTeacher);
  Map<String, dynamic> get me => {'from': myId, 'name': name, 'role': role, 'mic': mic, 'cam': cam, 'hand': hand};

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> start() async {
    await localRenderer.initialize();
    try {
      local = await navigator.mediaDevices.getUserMedia({
        'audio': {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true},
        'video': {
          'facingMode': 'user',
          'width': {'ideal': 640},
          'height': {'ideal': 480},
          'frameRate': {'ideal': 24},
        },
      });
    } catch (_) {
      try {
        local = await navigator.mediaDevices.getUserMedia({'audio': true, 'video': false});
        cam = false;
      } catch (e) {
        status = 'دسترسی به میکروفون/دوربین داده نشد. از تنظیمات گوشی اجازه بده.';
        _notify();
      }
    }
    if (local != null) localRenderer.srcObject = local;
    try {
      await Helper.setSpeakerphoneOn(true);
    } catch (_) {}
    status = 'در حال اتصال به سرور کلاس...';
    _notify();

    final ok = await mq.connect(willTopic: '$base/all', willMsg: jsonEncode({'t': 'bye', 'from': myId}));
    if (!ok) {
      status = 'اتصال برقرار نشد. اینترنت را بررسی کن و دوباره تلاش کن.';
      _notify();
      return;
    }
    connected = true;
    _sub = mq.listen(_onMessage);
    mq.subscribe('$base/all');
    mq.subscribe('$base/to/$myId');
    _send('all', {'t': 'hello', ...me});
    status = teacher ? 'کلاس شروع شد. منتظر ورود دانش‌آموزان...' : 'وارد کلاس شدی.';
    _ping = Timer.periodic(const Duration(seconds: 25), (_) => _send('all', {'t': 'ping', ...me}));
    _notify();
  }

  void _send(String to, Map<String, dynamic> data) => mq.publish('$base/$to', data);
  void _sendTo(String peerId, Map<String, dynamic> data) => _send('to/$peerId', {...data, 'from': myId});

  Future<Peer> _makePeer(String id, String pname, String prole) async {
    final existing = peers[id];
    if (existing != null) return existing;
    final p = Peer(id, pname, prole);
    peers[id] = p;
    await p.renderer.initialize();
    final pc = await createPeerConnection(ClassConfig.iceServers);
    p.pc = pc;
    pc.onIceCandidate = (RTCIceCandidate c) {
      if (c.candidate == null) return;
      _sendTo(id, {'t': 'ice', 'cand': c.candidate, 'mid': c.sdpMid, 'idx': c.sdpMLineIndex});
    };
    pc.onTrack = (RTCTrackEvent e) {
      if (e.streams.isNotEmpty) {
        p.stream = e.streams[0];
        p.renderer.srcObject = p.stream;
        _notify();
      }
    };
    pc.onConnectionState = (RTCPeerConnectionState s) {
      p.state = s.toString().split('.').last.replaceAll('RTCPeerConnectionState', '').toLowerCase();
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        _restart(p);
      }
      _notify();
    };
    final l = local;
    if (l != null) {
      for (final t in l.getTracks()) {
        await pc.addTrack(t, l);
      }
      if (l.getVideoTracks().isEmpty) {
        await pc.addTransceiver(
          kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
          init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
        );
      }
    } else {
      await pc.addTransceiver(kind: RTCRtpMediaType.RTCRtpMediaTypeAudio, init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly));
      await pc.addTransceiver(kind: RTCRtpMediaType.RTCRtpMediaTypeVideo, init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly));
    }
    _notify();
    return p;
  }

  Future<void> _offer(Peer p, {bool restart = false}) async {
    final pc = p.pc;
    if (pc == null) return;
    final offer = await pc.createOffer(restart ? {'iceRestart': true} : {});
    await pc.setLocalDescription(offer);
    _sendTo(p.id, {'t': 'offer', 'sdp': offer.sdp, ...me});
  }

  Future<void> _restart(Peer p) async {
    // Only the side with the "smaller" id restarts, to avoid glare.
    if (myId.compareTo(p.id) < 0) {
      try {
        await _offer(p, restart: true);
      } catch (_) {}
    }
  }

  Future<void> _flush(Peer p) async {
    final pc = p.pc;
    if (pc == null) return;
    for (final c in p.pending) {
      try {
        await pc.addCandidate(c);
      } catch (_) {}
    }
    p.pending.clear();
  }

  void _applyState(Peer p, Map<String, dynamic> d) {
    if (d['name'] is String) p.name = d['name'] as String;
    if (d['mic'] is bool) p.mic = d['mic'] as bool;
    if (d['cam'] is bool) p.cam = d['cam'] as bool;
    if (d['hand'] is bool) p.hand = d['hand'] as bool;
  }

  Future<void> _onMessage(String topic, Map<String, dynamic> d) async {
    final from = d['from'];
    if (from is! String || from == myId || ended) return;
    final t = d['t'];
    final pname = (d['name'] as String?) ?? 'مهمان';
    final prole = (d['role'] as String?) ?? 'student';
    try {
      switch (t) {
        case 'hello':
          if (peers.length >= ClassConfig.maxPeers) return;
          if (locked && teacher) {
            _sendTo(from, {'t': 'locked'});
            return;
          }
          final p = await _makePeer(from, pname, prole);
          _applyState(p, d);
          await _offer(p);
          break;
        case 'ping':
          final p = peers[from];
          if (p == null) {
            // we missed the hello (e.g. reconnect) -> the smaller id offers
            if (myId.compareTo(from) < 0) {
              final np = await _makePeer(from, pname, prole);
              _applyState(np, d);
              await _offer(np);
            }
          } else {
            _applyState(p, d);
          }
          break;
        case 'offer':
          final p = await _makePeer(from, pname, prole);
          _applyState(p, d);
          final pc = p.pc!;
          await pc.setRemoteDescription(RTCSessionDescription(d['sdp'] as String, 'offer'));
          p.remoteSet = true;
          await _flush(p);
          final ans = await pc.createAnswer({});
          await pc.setLocalDescription(ans);
          _sendTo(from, {'t': 'answer', 'sdp': ans.sdp, ...me});
          break;
        case 'answer':
          final p = peers[from];
          if (p?.pc == null) return;
          _applyState(p!, d);
          await p.pc!.setRemoteDescription(RTCSessionDescription(d['sdp'] as String, 'answer'));
          p.remoteSet = true;
          await _flush(p);
          break;
        case 'ice':
          final p = peers[from];
          if (p == null) return;
          final c = RTCIceCandidate(d['cand'] as String?, d['mid'] as String?, (d['idx'] as num?)?.toInt());
          if (p.remoteSet) {
            await p.pc?.addCandidate(c);
          } else {
            p.pending.add(c);
          }
          break;
        case 'state':
          final p = peers[from];
          if (p != null) _applyState(p, d);
          break;
        case 'chat':
          chat.add(ChatMsg(pname, (d['text'] as String?) ?? '', prole, false));
          unread++;
          break;
        case 'bye':
          await _removePeer(from);
          break;
        case 'locked':
          await _end('کلاس توسط استاد قفل شده است.');
          break;
        case 'cmd':
          if (prole != 'teacher') return;
          final c = d['c'];
          final target = d['target'];
          if (target != null && target != myId) return;
          if (c == 'mute') {
            if (mic) toggleMic();
          } else if (c == 'lower') {
            if (hand) toggleHand();
          } else if (c == 'end') {
            await _end('استاد کلاس را به پایان رساند.');
          } else if (c == 'kick') {
            await _end('استاد شما را از کلاس خارج کرد.');
          }
          break;
      }
    } catch (e) {
      debugPrint('signal error: $e');
    }
    _notify();
  }

  Future<void> _removePeer(String id) async {
    final p = peers.remove(id);
    if (p == null) return;
    try {
      await p.pc?.close();
    } catch (_) {}
    try {
      p.renderer.srcObject = null;
      await p.renderer.dispose();
    } catch (_) {}
    _notify();
  }

  void _broadcastState() => _send('all', {'t': 'state', ...me});

  void toggleMic() {
    mic = !mic;
    for (final t in local?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = mic;
    }
    _broadcastState();
    _notify();
  }

  void toggleCam() {
    cam = !cam;
    for (final t in local?.getVideoTracks() ?? <MediaStreamTrack>[]) {
      t.enabled = cam;
    }
    _broadcastState();
    _notify();
  }

  void toggleHand() {
    hand = !hand;
    _broadcastState();
    _notify();
  }

  Future<void> switchCamera() async {
    final v = local?.getVideoTracks() ?? <MediaStreamTrack>[];
    if (v.isNotEmpty) {
      try {
        await Helper.switchCamera(v.first);
      } catch (_) {}
    }
  }

  Future<void> toggleSpeaker() async {
    speaker = !speaker;
    try {
      await Helper.setSpeakerphoneOn(speaker);
    } catch (_) {}
    _notify();
  }

  void sendChat(String text) {
    final t = text.trim();
    if (t.isEmpty) return;
    chat.add(ChatMsg(name, t, role, true));
    _send('all', {'t': 'chat', 'text': t, ...me});
    _notify();
  }

  void markRead() {
    unread = 0;
    _notify();
  }

  // ---- teacher commands ----
  void muteAll() => _send('all', {'t': 'cmd', 'c': 'mute', ...me});
  void lowerAll() => _send('all', {'t': 'cmd', 'c': 'lower', ...me});
  void mutePeer(String id) => _send('all', {'t': 'cmd', 'c': 'mute', 'target': id, ...me});
  void kick(String id) {
    _send('all', {'t': 'cmd', 'c': 'kick', 'target': id, ...me});
    _removePeer(id);
  }

  void toggleLock() {
    locked = !locked;
    _notify();
  }

  void endForAll() {
    _send('all', {'t': 'cmd', 'c': 'end', ...me});
    _end('کلاس پایان یافت.');
  }

  Future<void> _end(String reason) async {
    if (ended) return;
    ended = true;
    endedReason = reason;
    _notify();
  }

  Future<void> leave() async {
    _ping?.cancel();
    if (connected) _send('all', {'t': 'bye', 'from': myId});
    await Future.delayed(const Duration(milliseconds: 250));
    await _sub?.cancel();
    mq.close();
    for (final id in peers.keys.toList()) {
      await _removePeer(id);
    }
    try {
      for (final t in local?.getTracks() ?? <MediaStreamTrack>[]) {
        await t.stop();
      }
      await local?.dispose();
    } catch (_) {}
    try {
      localRenderer.srcObject = null;
      await localRenderer.dispose();
    } catch (_) {}
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
