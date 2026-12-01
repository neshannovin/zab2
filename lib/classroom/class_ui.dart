import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../core/store.dart';
import '../ui/common.dart';
import 'class_service.dart';
import 'teacher_ui.dart';
import '../ui/mailbox.dart';

class ClassLobby extends StatefulWidget {
  const ClassLobby({super.key});
  @override
  State<ClassLobby> createState() => _ClassLobbyState();
}

class _ClassLobbyState extends State<ClassLobby> {
  final nameCtrl = TextEditingController(text: Store.name);
  final codeCtrl = TextEditingController();
  String? notice;
  bool loadingNotice = true;

  @override
  void initState() {
    super.initState();
    _loadNotice();
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadNotice() async {
    final n = await Notice.fetch(Store.teacherMainRoom);
    if (!mounted) return;
    setState(() {
      loadingNotice = false;
      notice = n?['text'] as String?;
    });
  }

  void _join(String room) {
    final name = nameCtrl.text.trim();
    if (name.isEmpty) {
      toast(context, 'لطفاً نامت را وارد کن تا استاد بشناسدت');
      return;
    }
    Store.name = name;
    push(context, ClassRoomPage(room: room, name: name, teacher: false, title: room == Store.teacherMainRoom ? 'کلاس استاد ${Store.teacherName}' : 'کلاس $room'));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('کلاس آنلاین')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 100), children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(gradient: const LinearGradient(colors: [kBrand, kBrand2]), borderRadius: BorderRadius.circular(22)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Row(children: [
              CircleAvatar(radius: 26, backgroundColor: Colors.white, child: Icon(Icons.school_rounded, color: kBrand, size: 30)),
              SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('کلاس استاد ${Store.teacherName}', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                  Text('ویدیو، صدا، چت و دست بالا بردن — بدون نیاز به ثبت‌نام', style: TextStyle(color: Colors.white70, fontSize: 12.5)),
                ]),
              ),
            ]),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white.withAlpha(40), borderRadius: BorderRadius.circular(14)),
              child: Text(
                loadingNotice ? 'در حال دریافت اطلاعیه کلاس...' : (notice == null || notice!.isEmpty ? 'اطلاعیه‌ای ثبت نشده است.' : '📢 $notice'),
                style: const TextStyle(color: Colors.white, height: 1.6),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 6),
        ValueListenableBuilder<int>(
          valueListenable: Store.tick,
          builder: (context, _, __) => MenuTile(
            icon: Icons.mark_email_unread_rounded,
            color: kPink,
            title: 'تکالیف و پیام‌های استاد',
            subtitle: Store.pendingCount > 0 ? '${Store.pendingCount} تکلیف منتظر توست' : 'تکالیف، آزمون‌ها، پیام صوتی و بازخوردها',
            badge: Store.pendingCount > 0 ? '${Store.pendingCount}' : null,
            onTap: () => push(context, const MailboxPage()),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: nameCtrl,
          decoration: const InputDecoration(labelText: 'نام نمایشی تو در کلاس', border: OutlineInputBorder(), prefixIcon: Icon(Icons.person_rounded)),
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
          onPressed: () => _join(Store.teacherMainRoom),
          icon: const Icon(Icons.video_call_rounded),
          label: const Text('ورود به کلاس استاد', style: TextStyle(fontSize: 16)),
        ),
        const SectionTitle('ورود با کد کلاس'),
        Row(children: [
          Expanded(
            child: TextField(
              controller: codeCtrl,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(hintText: 'مثلاً 482913', border: OutlineInputBorder()),
            ),
          ),
          const SizedBox(width: 10),
          FilledButton.tonal(
            onPressed: () {
              final c = sanitizeRoom(codeCtrl.text);
              if (c.isEmpty) {
                toast(context, 'کد کلاس را وارد کن');
                return;
              }
              _join(c);
            },
            child: const Text('ورود'),
          ),
        ]),
        const SizedBox(height: 12),
        const InfoBox('برای بهترین کیفیت: از هدفون استفاده کن، به Wi-Fi وصل شو و هنگام ورود اجازه دسترسی به دوربین و میکروفون را بده. تصویر و صدا مستقیم بین گوشی‌ها رد و بدل می‌شود (P2P).',
            icon: Icons.headset_mic_rounded),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => push(context, Store.teacherLogged ? const TeacherHome() : const TeacherLogin()),
          icon: const Icon(Icons.admin_panel_settings_rounded),
          label: const Text('ورود استاد'),
        ),
      ]),
    );
  }
}

class TeacherLogin extends StatefulWidget {
  const TeacherLogin({super.key});
  @override
  State<TeacherLogin> createState() => _TeacherLoginState();
}

class _TeacherLoginState extends State<TeacherLogin> {
  final u = TextEditingController();
  final p = TextEditingController();
  bool hide = true;

  @override
  void dispose() {
    u.dispose();
    p.dispose();
    super.dispose();
  }

  void _login() {
    if (u.text.trim().toLowerCase() == Store.teacherUser && p.text == Store.teacherPass) {
      Store.teacherLogged = true;
      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const TeacherHome()));
    } else {
      toast(context, 'نام کاربری یا رمز عبور اشتباه است');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('ورود استاد')),
        body: ListView(padding: const EdgeInsets.all(20), children: [
          const Icon(Icons.lock_person_rounded, size: 80, color: kBrand),
          const SizedBox(height: 16),
          TextField(
            controller: u,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(labelText: 'نام کاربری', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: p,
            obscureText: hide,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: 'رمز عبور',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(icon: Icon(hide ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => hide = !hide)),
            ),
            onSubmitted: (_) => _login(),
          ),
          const SizedBox(height: 18),
          FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)), onPressed: _login, child: const Text('ورود')),
        ]),
      );
}

class ClassRoomPage extends StatefulWidget {
  final String room, name, title;
  final bool teacher;
  const ClassRoomPage({super.key, required this.room, required this.name, required this.teacher, required this.title});
  @override
  State<ClassRoomPage> createState() => _ClassRoomPageState();
}

class _ClassRoomPageState extends State<ClassRoomPage> {
  late final ClassSession s;
  bool _endShown = false;

  @override
  void initState() {
    super.initState();
    s = ClassSession(room: widget.room, name: widget.name, teacher: widget.teacher);
    s.addListener(_changed);
    s.start();
  }

  void _changed() {
    if (s.ended && !_endShown && mounted) {
      _endShown = true;
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: const Text('پایان کلاس'),
          content: Text(s.endedReason ?? ''),
          actions: [
            FilledButton(
                onPressed: () {
                  Navigator.pop(c);
                  Navigator.pop(context);
                },
                child: const Text('باشه')),
          ],
        ),
      );
    }
  }

  @override
  void dispose() {
    s.removeListener(_changed);
    s.leave().whenComplete(() => s.dispose());
    super.dispose();
  }

  Widget _tile({required String name, RTCVideoRenderer? r, required bool video, required bool mic, bool hand = false, bool isTeacher = false, bool mirror = false, String? state}) {
    return Container(
      margin: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1B2E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: hand ? kAccent : (isTeacher ? kBrand2 : Colors.transparent), width: 2.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(fit: StackFit.expand, children: [
        if (video && r != null)
          RTCVideoView(r, mirror: mirror, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover)
        else
          Center(
            child: CircleAvatar(
              radius: 30,
              backgroundColor: isTeacher ? kBrand : Colors.blueGrey,
              child: Text(name.isEmpty ? '?' : name.characters.first, style: const TextStyle(color: Colors.white, fontSize: 24)),
            ),
          ),
        Positioned(
          left: 6,
          right: 6,
          bottom: 6,
          child: Row(children: [
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                child: Text('${isTeacher ? "👩‍🏫 " : ""}$name', overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 12)),
              ),
            ),
            const SizedBox(width: 4),
            if (!mic) const CircleAvatar(radius: 11, backgroundColor: kBad, child: Icon(Icons.mic_off, size: 13, color: Colors.white)),
            if (hand) const Padding(padding: EdgeInsets.only(left: 4), child: Text('✋', style: TextStyle(fontSize: 18))),
          ]),
        ),
        if (state != null && state != 'connected')
          Positioned(
            top: 6,
            right: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
              child: Text(state, style: const TextStyle(color: Colors.white70, fontSize: 10)),
            ),
          ),
      ]),
    );
  }

  void _openChat() {
    s.markRead();
    final ctrl = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (c) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(c).size.height * 0.6,
          child: AnimatedBuilder(
            animation: s,
            builder: (_, __) => Column(children: [
              const Padding(padding: EdgeInsets.all(12), child: Text('گفتگوی کلاس', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
              Expanded(
                child: ListView(reverse: true, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                  for (final m in s.chat.reversed)
                    Align(
                      alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        padding: const EdgeInsets.all(10),
                        constraints: const BoxConstraints(maxWidth: 280),
                        decoration: BoxDecoration(
                          color: m.mine ? kBrand.withAlpha(40) : (m.role == 'teacher' ? kAccent.withAlpha(50) : Colors.grey.withAlpha(40)),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(m.name, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          Text(m.text),
                        ]),
                      ),
                    ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      controller: ctrl,
                      decoration: const InputDecoration(hintText: 'پیام...', border: OutlineInputBorder()),
                      onSubmitted: (v) {
                        s.sendChat(v);
                        ctrl.clear();
                      },
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.send_rounded, color: kBrand),
                    onPressed: () {
                      s.sendChat(ctrl.text);
                      ctrl.clear();
                    },
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    ).whenComplete(() => s.markRead());
  }

  void _openPeople() {
    showModalBottomSheet<void>(
      context: context,
      builder: (c) => AnimatedBuilder(
        animation: s,
        builder: (_, __) => ListView(padding: const EdgeInsets.all(12), children: [
          Text('شرکت‌کنندگان (${s.peers.length + 1})', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
          if (s.teacher)
            Wrap(spacing: 8, children: [
              ActionChip(avatar: const Icon(Icons.mic_off, size: 18), label: const Text('بی‌صدا کردن همه'), onPressed: s.muteAll),
              ActionChip(avatar: const Text('✋'), label: const Text('پایین آوردن دست‌ها'), onPressed: s.lowerAll),
              ActionChip(
                avatar: Icon(s.locked ? Icons.lock : Icons.lock_open, size: 18),
                label: Text(s.locked ? 'کلاس قفل است' : 'قفل کردن کلاس'),
                onPressed: s.toggleLock,
              ),
            ]),
          ListTile(leading: const Icon(Icons.person), title: Text('${s.name} (من)')),
          for (final p in s.peers.values)
            ListTile(
              leading: Icon(p.isTeacher ? Icons.school : Icons.person_outline, color: p.isTeacher ? kBrand : null),
              title: Text('${p.name}${p.hand ? '  ✋' : ''}'),
              subtitle: Text(p.state),
              trailing: s.teacher
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(icon: Icon(p.mic ? Icons.mic : Icons.mic_off), onPressed: () => s.mutePeer(p.id)),
                      IconButton(icon: const Icon(Icons.person_remove, color: kBad), onPressed: () => s.kick(p.id)),
                    ])
                  : Icon(p.mic ? Icons.mic : Icons.mic_off),
            ),
        ]),
      ),
    );
  }

  Widget _ctl(IconData ic, String label, VoidCallback f, {Color? bg, int badge = 0}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Stack(clipBehavior: Clip.none, children: [
            InkWell(
              onTap: f,
              customBorder: const CircleBorder(),
              child: CircleAvatar(radius: 24, backgroundColor: bg ?? Colors.white24, child: Icon(ic, color: Colors.white)),
            ),
            if (badge > 0)
              Positioned(
                top: -4,
                right: -4,
                child: CircleAvatar(radius: 10, backgroundColor: kBad, child: Text('$badge', style: const TextStyle(fontSize: 11, color: Colors.white))),
              ),
          ]),
          const SizedBox(height: 3),
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10.5)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: s,
      builder: (context, _) {
        final peers = s.peers.values.toList();
        Peer? featured;
        if (!s.teacher) {
          for (final p in peers) {
            if (p.isTeacher) featured = p;
          }
        }
        final others = peers.where((p) => p != featured).toList();
        final tiles = <Widget>[
          _tile(name: '${s.name} (من)', r: s.localRenderer, video: s.cam && s.local != null, mic: s.mic, hand: s.hand, isTeacher: s.teacher, mirror: true),
          for (final p in others) _tile(name: p.name, r: p.renderer, video: p.cam && p.stream != null, mic: p.mic, hand: p.hand, isTeacher: p.isTeacher, state: p.state),
        ];
        return Scaffold(
          backgroundColor: const Color(0xFF12101C),
          appBar: AppBar(
            backgroundColor: const Color(0xFF12101C),
            foregroundColor: Colors.white,
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(widget.title, style: const TextStyle(fontSize: 16)),
              Text('${peers.length + 1} نفر • ${s.status}', style: const TextStyle(fontSize: 11, color: Colors.white60)),
            ]),
            actions: [IconButton(onPressed: _openPeople, icon: const Icon(Icons.groups_rounded))],
          ),
          body: SafeArea(
            child: Column(children: [
              if (!s.teacherPresent && s.connected)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.all(8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: kAccent.withAlpha(50), borderRadius: BorderRadius.circular(12)),
                  child: const Text('⏳ استاد هنوز وارد کلاس نشده‌اند. به محض ورود، تصویر ایشان اینجا نمایش داده می‌شود.',
                      style: TextStyle(color: Colors.white)),
                ),
              if (featured != null)
                Expanded(
                  flex: 3,
                  child: _tile(
                      name: featured.name, r: featured.renderer, video: featured.cam && featured.stream != null,
                      mic: featured.mic, hand: featured.hand, isTeacher: true, state: featured.state),
                ),
              Expanded(
                flex: 2,
                child: GridView.count(
                  crossAxisCount: tiles.length <= 2 && featured == null ? 1 : 2,
                  childAspectRatio: tiles.length <= 2 && featured == null ? 1.3 : 0.9,
                  padding: const EdgeInsets.all(4),
                  children: tiles,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    _ctl(s.mic ? Icons.mic : Icons.mic_off, 'میکروفون', s.toggleMic, bg: s.mic ? null : kBad),
                    _ctl(s.cam ? Icons.videocam : Icons.videocam_off, 'دوربین', s.toggleCam, bg: s.cam ? null : kBad),
                    _ctl(Icons.cameraswitch_rounded, 'چرخش', s.switchCamera),
                    _ctl(s.speaker ? Icons.volume_up : Icons.hearing, s.speaker ? 'بلندگو' : 'گوشی', s.toggleSpeaker),
                    if (!s.teacher) _ctl(Icons.back_hand_rounded, 'دست', s.toggleHand, bg: s.hand ? kAccent : null),
                    _ctl(Icons.chat_rounded, 'گفتگو', _openChat, badge: s.unread),
                    if (s.teacher) _ctl(Icons.stop_circle_rounded, 'پایان برای همه', s.endForAll, bg: kBad),
                    _ctl(Icons.call_end_rounded, 'خروج', () => Navigator.pop(context), bg: kBad),
                  ]),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }
}
