// Team tab: members, roles/permissions, app assignment, task assignment.
// Data is saved on-device (SharedPreferences) and each change is also
// queued to Firebase (type=team_update) so the backend can sync it.
// Real multi-user login/invite enforcement needs Firebase Auth +
// owner rules on the server; until then roles are enforced in this
// app's UI only (viewer = read-only) and are NOT a security boundary.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'admin.dart' show cardBox, t;
import 'data.dart';

const kRoles = ['Owner','Manager','Developer','Designer','Tester','Marketing','Accountant'];
const kRolePerms = <String, String>{
  'Owner': 'Sob kichu: team add/remove/role, app, notification, approval',
  'Manager': 'Task vag + approval, team bodol na',
  'Developer': 'Assign kora app-er code/kaj',
  'Designer': 'Logo/UI/design kaj',
  'Tester': 'Test kore report',
  'Marketing': 'Store listing/promotion kaj',
  'Accountant': 'Aay/khoroch hisab dekha',
};

class TeamMember {
  TeamMember(this.name, this.email, this.role, this.apps);
  String name, email, role;
  List<String> apps;
  Map<String, Object?> toJson() =>
      {'name': name, 'email': email, 'role': role, 'apps': apps};
  static TeamMember fromJson(Map j) => TeamMember(
      '${j['name']}', '${j['email']}', '${j['role']}',
      [for (final a in (j['apps'] as List? ?? [])) '$a']);
}

class TeamTask {
  TeamTask(this.title, this.member, this.app, this.done,
      [this.deadline = '', this.status = 'pending']);
  String title, member, app, deadline, status; // pending/submitted/approved/rejected
  bool done;
  Map<String, Object?> toJson() => {'title': title, 'member': member,
      'app': app, 'done': done, 'deadline': deadline, 'status': status};
  static TeamTask fromJson(Map j) => TeamTask('${j['title']}',
      '${j['member']}', '${j['app']}', j['done'] == true,
      '${j['deadline'] ?? ''}', '${j['status'] ?? 'pending'}');
}

class TeamTab extends StatefulWidget {
  const TeamTab({super.key});
  @override
  State<TeamTab> createState() => _TeamTabState();
}

class _TeamTabState extends State<TeamTab> {
  List<TeamMember> _members = [];
  List<TeamTask> _tasks = [];
  String _myRole = 'Owner';
  String _me = 'Sajib (ami)';
  List<String> _activity = [];
  String _msg = '';
  bool get _canEdit => _myRole == 'Owner'; // add/remove/role shudhu owner
  bool get _canTask => _myRole == 'Owner' || _myRole == 'Manager';
  bool get _canApprove => _canTask;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    final m = p.getString('team_members');
    final tk = p.getString('team_tasks');
    final act = p.getStringList('team_activity') ?? [];
    setState(() {
      _members = m == null
          ? [TeamMember('Sajib (ami)', '', 'Owner', [])]
          : [for (final j in jsonDecode(m) as List) TeamMember.fromJson(j as Map)];
      _tasks = tk == null
          ? []
          : [for (final j in jsonDecode(tk) as List) TeamTask.fromJson(j as Map)];
      _activity = act;
    });
  }

  Future<void> _save(String what) async {
    _activity.insert(0,
        '${DateTime.now().toString().substring(0, 16)} • $_me ($_myRole) • $what');
    if (_activity.length > 100) _activity = _activity.sublist(0, 100);
    final p = await SharedPreferences.getInstance();
    await p.setStringList('team_activity', _activity);
    await p.setString(
        'team_members', jsonEncode([for (final m in _members) m.toJson()]));
    await p.setString(
        'team_tasks', jsonEncode([for (final x in _tasks.where((x) => _canTask || x.member == _me)) x.toJson()]));
    final r = await firestoreCreate('team_update', {
      'app': 'dashboard',
      'change': what, 'by': _me, 'activity': _activity.first,
      'members': jsonEncode([for (final m in _members) m.toJson()]),
      'tasks': jsonEncode([for (final x in _tasks.where((x) => _canTask || x.member == _me)) x.toJson()]),
    });
    if (mounted) setState(() => _msg = 'Save hoyeche. $r');
  }

  Future<void> _addMember() async {
    final name = TextEditingController();
    final email = TextEditingController();
    var role = 'Developer';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: const Text('Team member add'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Nam')),
            TextField(controller: email, decoration: const InputDecoration(labelText: 'Email')),
            DropdownButton<String>(
              value: role,
              isExpanded: true,
              items: [for (final r in kRoles) DropdownMenuItem(value: r, child: Text('$r — ${kRolePerms[r]}'))],
              onChanged: (v) => setS(() => role = v ?? role),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Bad')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) {
      setState(() => _members.add(
          TeamMember(name.text.trim(), email.text.trim(), role, [])));
      await _save('member_add');
    }
  }

  Future<void> _assignApps(TeamMember m) async {
    final picked = {...m.apps};
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: Text('${m.name}-er app'),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(shrinkWrap: true, children: [
              for (final a in kAppCatalog)
                CheckboxListTile(
                  dense: true,
                  title: Text(a.name),
                  value: picked.contains(a.tag),
                  onChanged: (v) => setS(
                      () => v == true ? picked.add(a.tag) : picked.remove(a.tag)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Bad')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok == true) {
      setState(() => m.apps = picked.toList());
      await _save('app_assign');
    }
  }

  Future<void> _addTask() async {
    if (_members.isEmpty) return;
    final title = TextEditingController();
    final deadline = TextEditingController();
    var member = _members.first.name;
    var app = kAppCatalog.first.tag;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: const Text('Task assign'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: title, decoration: const InputDecoration(labelText: 'Kaj ki')),
            TextField(controller: deadline, decoration: const InputDecoration(labelText: 'Deadline (2026-12-31)')),
            DropdownButton<String>(
              value: member, isExpanded: true,
              items: [for (final m in _members) DropdownMenuItem(value: m.name, child: Text(m.name))],
              onChanged: (v) => setS(() => member = v ?? member),
            ),
            DropdownButton<String>(
              value: app, isExpanded: true,
              items: [for (final a in kAppCatalog) DropdownMenuItem(value: a.tag, child: Text(a.name))],
              onChanged: (v) => setS(() => app = v ?? app),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Bad')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Assign')),
          ],
        ),
      ),
    );
    if (ok == true && title.text.trim().isNotEmpty) {
      setState(() => _tasks.add(TeamTask(title.text.trim(), member, app, false, deadline.text.trim())));
      await _save('task_assign');
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          cardBox(Row(children: [
            Expanded(child: Text('Amar role (preview)', style: t(15))),
            DropdownButton<String>(
              value: _myRole,
              dropdownColor: const Color(0xFF241B57),
              style: t(15),
              items: [for (final r in kRoles) DropdownMenuItem(value: r, child: Text(r))],
              onChanged: (v) => setState(() => _myRole = v ?? _myRole),
            ),
          ])),
          const SizedBox(height: 8),
          cardBox(Row(children: [
            Expanded(child: Text('Ami ke (nijer kaj dekhbo)', style: t(15))),
            DropdownButton<String>(
              value: _members.any((m) => m.name == _me) ? _me : null,
              dropdownColor: const Color(0xFF241B57), style: t(15),
              items: [for (final m in _members) DropdownMenuItem(value: m.name, child: Text(m.name))],
              onChanged: (v) => setState(() {
                _me = v ?? _me;
                _myRole = _members.firstWhere((m) => m.name == _me).role;
              }),
            ),
          ])),
          const SizedBox(height: 8),
          Text('Role permission: ${kRolePerms[_myRole]}',
              style: t(13, FontWeight.w600, Colors.white70)),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: Text('Team (${_members.length})', style: t(18))),
            FilledButton.icon(
              onPressed: _canEdit ? _addMember : null,
              icon: const Icon(Icons.person_add),
              label: const Text('Member add'),
            ),
          ]),
          const SizedBox(height: 8),
          for (final m in _members)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: cardBox(Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      CircleAvatar(child: Text(m.name.isEmpty ? '?' : m.name[0].toUpperCase())),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                            Text(m.name, style: t(16)),
                            Text(m.email.isEmpty ? 'email nai' : m.email,
                                style: t(13, FontWeight.w600, Colors.white60)),
                          ])),
                      DropdownButton<String>(
                        value: m.role,
                        dropdownColor: const Color(0xFF241B57),
                        style: t(14),
                        items: [for (final r in kRoles) DropdownMenuItem(value: r, child: Text(r))],
                        onChanged: _canEdit
                            ? (v) async {
                                setState(() => m.role = v ?? m.role);
                                await _save('role_change');
                              }
                            : null,
                      ),
                      if (_canEdit && m.email.contains('@'))
                        IconButton(
                          icon: const Icon(Icons.mail_outline, color: Colors.white70),
                          tooltip: 'Email invite',
                          onPressed: () async {
                            final uri = Uri.parse('mailto:${m.email}'
                                '?subject=${Uri.encodeComponent('Sajib Play Studio team invite')}'
                                '&body=${Uri.encodeComponent('Apnake ${m.role} hisebe team-e add kora hoyeche. Assign kora app: ${m.apps.map(appLabelOf).join(', ')}. Dashboard-e email + fingerprint diye login korun. Secret karo sathe share korben na.')}');
                            await launchUrl(uri);
                            await _save('invite_email ${m.email}');
                          },
                        ),
                      if (_canEdit && m.role != 'Owner')
                        IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                          onPressed: () async {
                            setState(() => _members.remove(m));
                            await _save('member_remove');
                          },
                        ),
                    ]),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      if (m.apps.isEmpty)
                        Text('App assign hoy ni', style: t(13, FontWeight.w600, Colors.white54)),
                      for (final tag in m.apps)
                        Chip(label: Text(appLabelOf(tag), style: t(12))),
                      if (_canEdit)
                        ActionChip(
                          label: const Text('App assign'),
                          onPressed: () => _assignApps(m),
                        ),
                    ]),
                  ])),
            ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: Text('Task (${_tasks.where((x) => !x.done).length} baki)', style: t(18))),
            FilledButton.icon(
              onPressed: _canTask ? _addTask : null,
              icon: const Icon(Icons.add_task),
              label: const Text('Task assign'),
            ),
          ]),
          const SizedBox(height: 8),
          if (_tasks.isEmpty)
            Text('Task nai', style: t(14, FontWeight.w600, Colors.white54)),
          for (final x in _tasks.where((x) => _canTask || x.member == _me))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: cardBox(Row(children: [
                Checkbox(
                  value: x.done,
                  onChanged: _canTask
                      ? (v) async {
                          setState(() => x.done = v ?? false);
                          await _save('task_done');
                        }
                      : null,
                ),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(x.title,
                          style: t(15).copyWith(
                              decoration:
                                  x.done ? TextDecoration.lineThrough : null)),
                      Text('${x.member} • ${appLabelOf(x.app)}${x.deadline.isEmpty ? '' : ' • deadline ${x.deadline}'} • ${x.status}',
                          style: t(13, FontWeight.w600, Colors.white60)),
                    ])),
                if (x.member == _me && x.status == 'pending')
                  TextButton(
                    onPressed: () async {
                      setState(() => x.status = 'submitted');
                      await _save('task_submit ${x.title}');
                    },
                    child: const Text('Submit'),
                  ),
                if (_canApprove && x.status == 'submitted') ...[
                  IconButton(
                    icon: const Icon(Icons.check_circle, color: Color(0xFF46D26E)),
                    tooltip: 'Approve',
                    onPressed: () async {
                      setState(() { x.status = 'approved'; x.done = true; });
                      await _save('task_approve ${x.title}');
                    },
                  ),
                  IconButton(
                    icon: const Icon(Icons.cancel, color: Colors.redAccent),
                    tooltip: 'Reject',
                    onPressed: () async {
                      setState(() => x.status = 'rejected');
                      await _save('task_reject ${x.title}');
                    },
                  ),
                ],
                if (_canEdit)
                  IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                    onPressed: () async {
                      setState(() => _tasks.remove(x));
                      await _save('task_remove');
                    },
                  ),
              ])),
            ),
          if (_msg.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_msg, style: t(13, FontWeight.w700, const Color(0xFF46D26E)))),
          const SizedBox(height: 14),
          Text('Activity record', style: t(18)),
          const SizedBox(height: 8),
          if (_activity.isEmpty)
            Text('Activity nai', style: t(14, FontWeight.w600, Colors.white54)),
          for (final a in _activity.take(20))
            Padding(padding: const EdgeInsets.only(bottom: 6),
                child: Text('• $a', style: t(13, FontWeight.w600, Colors.white70))),
          const SizedBox(height: 12),
          Text(
              'Note: ekhon team data ei phone + Go server queue-te save hoy. '
              'Login: owner email + fingerprint ache. Onno member nijer phone theke login kore kaj korte hole Go server login '
              'login + server rules lagbe — seta backend-e baki.',
              style: t(13, FontWeight.w600, Colors.amber)),
        ],
      );
}
