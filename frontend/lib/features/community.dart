import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Badge;
import 'package:flutter/services.dart';

import '../core/state.dart';
import '../core/ui.dart';

Widget? communityScreen(HealthState s) => switch (s.route) {
  'peers' => _Peers(s),
  'invite-peer' => _InvitePeer(s),
  'sharing' => _Sharing(s, key: ValueKey('sharing-${s.selectedPeerId}')),
  'peer-progress' => _PeerProgress(s),
  'settings' => _Settings(s),
  'reminders' => _Reminders(s),
  'change-password' => _ChangePassword(s),
  'privacy' => _Privacy(s),
  _ => null,
};
final _inviteExpiries = Expando<DateTime>('preview invitation expiry');
final _reports = Expando<Map<String, String>>('local peer reports');

const _sharingLabels = ['Habit consistency', 'Workout count', 'Active days'];

Widget _peerAvatar(Peer p, {double size = 44, bool sharing = false}) {
  final asset = p.id == 'riya'
      ? (sharing ? '64944ae260430773' : '449ed8db092ac8db')
      : p.id == 'kabir'
      ? 'd2b52ef341c8a3d5'
      : null;
  return asset == null
      ? CircleAvatar(
          radius: size / 2,
          backgroundColor: H.sage,
          child: Text(p.name[0], style: H.serif(22)),
        )
      : ClipOval(
          child: Image.asset(
            'assets/stitch_images/$asset.png',
            width: size,
            height: size,
            fit: BoxFit.cover,
          ),
        );
}

Widget _mint(Widget child, {Color color = H.mint}) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(14),
  decoration: BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(12),
  ),
  child: child,
);

class _Peers extends StatelessWidget {
  const _Peers(this.s);
  final HealthState s;
  @override
  Widget build(BuildContext context) {
    final accepted = s.peers.where((p) => p.accepted && !p.blocked).toList();
    final requests = s.peers
        .where((p) => p.incoming && !p.accepted && !p.blocked)
        .toList();
    return HealthShell(
      state: s,
      title: 'Peers',
      section: 'Peers',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          const Heading(
            'Peers & Quiet Companionship',
            eyebrow: 'Mindful Community',
            subtitle: 'A private, mutual circle. Share consistency markers with people you trust.',
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Column(
              children: [
                Image.asset(
                  'assets/stitch_images/peers-hero.png',
                  height: 132,
                  width: double.infinity,
                  fit: BoxFit.cover,
                ),
                _mint(
                  const Text(
                    'Quiet accountability nurtures calm perseverance.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          ActionButton(
            'Invite peer',
            icon: Icons.person_add_alt,
            onPressed: () => s.go('invite-peer'),
          ),
          Heading(
            'Pending invitations',
            size: 23,
            subtitle: requests.isEmpty
                ? 'No pending invitations. Your circle is at rest.'
                : 'Awaiting mutual consent',
          ),
          ...requests.map(
            (p) => Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: gap([
                  Row(
                    children: [
                      _peerAvatar(p),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Heading(
                          p.name,
                          size: 20,
                          subtitle: 'Incoming invitation · Sample',
                        ),
                      ),
                    ],
                  ),
                  const Note(
                    'Mutual acceptance is required before any progress markers are visible.',
                    icon: Icons.shield_outlined,
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: ActionButton(
                          'Decline',
                          secondary: true,
                          icon: Icons.close,
                          onPressed: () {
                            s.peers.remove(p);
                            s.changed();
                            toast(context, 'Request declined');
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ActionButton(
                          'Accept',
                          icon: Icons.check,
                          onPressed: () {
                            p.accepted = true;
                            p.incoming = false;
                            s.selectedPeerId = p.id;
                            s.go('sharing');
                          },
                        ),
                      ),
                    ],
                  ),
                ]),
              ),
            ),
          ),
          Heading(
            'Your connections',
            size: 23,
            subtitle: '${accepted.length} connected peers',
          ),
          ...accepted.map(
            (p) => Panel(
              padding: 18,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: gap([
                  Row(
                    children: [
                      _peerAvatar(p),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Heading(
                          p.name,
                          size: 21,
                          subtitle: 'Active connection',
                        ),
                      ),
                      Badge(
                        p.sharing.any((v) => v)
                            ? 'Sharing enabled'
                            : 'Sharing paused',
                      ),
                    ],
                  ),
                  _mint(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.sharing.any((v) => v)
                              ? 'Sharing ${p.sharing.where((v) => v).length} selected metrics'
                              : 'You are not sharing any metrics with ${p.name}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        const SizedBox(height: 7),
                        const Text(
                          'Your peer chooses separately what to share with you.',
                          style: TextStyle(fontSize: 11, color: H.muted),
                        ),
                      ],
                    ),
                  ),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 14,
                    runSpacing: 4,
                    children: [
                      TextButton(
                        onPressed: () {
                          s.selectedPeerId = p.id;
                          s.go('sharing');
                        },
                        child: const Text(
                          'Sharing settings',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          s.selectedPeerId = p.id;
                          s.go('peer-progress');
                        },
                        child: const Text(
                          'View progress  →',
                          style: TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ], space: 14),
              ),
            ),
          ),
          const Note(
            'Private by Design\nOnly peers you explicitly connect with can see the aggregate metrics you choose. Weight, phone number, workout details, and saved summaries stay private.',
            icon: Icons.shield_outlined,
          ),
        ]),
      ),
    );
  }
}

class _InvitePeer extends StatefulWidget {
  const _InvitePeer(this.s);
  final HealthState s;
  @override
  State<_InvitePeer> createState() => _InvitePeerState();
}

class _InvitePeerState extends State<_InvitePeer> {
  final code = TextEditingController();
  final form = GlobalKey<FormState>();
  late final DateTime expires;
  @override
  void initState() {
    super.initState();
    expires = _inviteExpiries[widget.s] ??= istNow.add(
      const Duration(hours: 24),
    );
  }

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Future<void> copy(String value, String message) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) toast(context, message);
  }

  @override
  Widget build(BuildContext context) => HealthShell(
    state: widget.s,
    title: 'Peer Invitation',
    section: 'Peers',
    showBack: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: gap([
        const Heading(
          'Connect with a peer',
          eyebrow: 'Mutual Invitation',
          subtitle: 'A connection requires mutual acceptance. Your peer cannot view any metrics until you choose what to share.',
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: gap([
              const Badge('Your unique invite code'),
              _mint(
                Row(
                  children: [
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'PEER PASSCODE',
                            style: TextStyle(fontSize: 10, color: H.muted),
                          ),
                          SizedBox(height: 6),
                          Text(
                            'ARJUN26',
                            style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy invite code',
                      onPressed: () => copy('ARJUN26', 'Invite code copied'),
                      icon: const Icon(Icons.copy_outlined),
                    ),
                  ],
                ),
              ),
              Text(
                'Valid for 24 hours · Expires ${stamp(expires)}',
                style: const TextStyle(fontSize: 11, color: H.muted),
              ),
              ActionButton(
                'Share invite',
                icon: Icons.ios_share,
                onPressed: () => copy(
                  'Join me in FitTribe. Preview invitation code: ARJUN26. Link: https://fittribe.example/invite/ARJUN26',
                  'Invitation copied. Paste it into your preferred messaging app.',
                ),
              ),
              ActionButton(
                'Copy invite link',
                secondary: true,
                icon: Icons.link,
                onPressed: () => copy(
                  'https://fittribe.example/invite/ARJUN26',
                  'Preview invitation link copied',
                ),
              ),
              const Text(
                'Clipboard handoff only. Paste the invitation into your preferred messaging app; no message is sent.',
                style: TextStyle(fontSize: 11, color: H.muted),
              ),
            ]),
          ),
        ),
        const Note(
          'Private & Local\nThis preview does not request your contacts or address book. Invitation links are illustrative and do not open a live service.',
          icon: Icons.shield_outlined,
        ),
        const Center(
          child: Text('OR', style: TextStyle(fontSize: 12, color: H.muted)),
        ),
        Panel(
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                const Heading(
                  'Have an invite code?',
                  size: 23,
                  subtitle: 'Enter a code received from a friend to connect.',
                ),
                Field(
                  'Peer invite code',
                  controller: code,
                  hint: 'E.G. NISHA26',
                  validator: (v) {
                    final input = v?.trim().toUpperCase() ?? '';
                    if (input.isEmpty) return 'Enter an invitation code';
                    if (input == 'EXPIRED') {
                      return 'This invitation has expired';
                    }
                    if (input == 'ARJUN26') {
                      return 'This is your own invitation';
                    }
                    if (input != 'NISHA26') {
                      return 'Code not found. Try NISHA26 in this preview.';
                    }
                    if (widget.s.peers.any((p) => p.id == 'nisha')) {
                      return 'You have already used this invitation';
                    }
                    return null;
                  },
                ),
                const Text(
                  'Preview examples: NISHA26 is valid; EXPIRED has expired.',
                  style: TextStyle(fontSize: 11, color: H.muted),
                ),
                ActionButton(
                  'Accept invitation',
                  icon: Icons.person_add_alt,
                  onPressed: () {
                    if (!form.currentState!.validate()) return;
                    widget.s.peers.add(Peer('nisha', 'Nisha'));
                    widget.s.selectedPeerId = 'nisha';
                    widget.s.go('sharing');
                  },
                ),
              ]),
            ),
          ),
        ),
      ]),
    ),
  );
}

class _Sharing extends StatefulWidget {
  const _Sharing(this.s, {super.key});
  final HealthState s;
  @override
  State<_Sharing> createState() => _SharingState();
}

class _SharingState extends State<_Sharing> {
  late List<bool> values;
  @override
  void initState() {
    super.initState();
    values = [...widget.s.selectedPeer.sharing];
  }

  @override
  Widget build(BuildContext context) {
    final peer = widget.s.selectedPeer;
    return HealthShell(
      state: widget.s,
      title: 'Sharing Settings',
      section: 'Peers',
      showBack: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                Row(
                  children: [
                    _peerAvatar(peer, sharing: true, size: 52),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Heading(
                        'Sharing with ${peer.name}',
                        eyebrow: 'Accountability Circle',
                        size: 22,
                        subtitle: 'Active Peer Companion',
                      ),
                    ),
                  ],
                ),
                Text(
                  'Choose the high-level aggregate consistency markers ${peer.name} is allowed to view. You can adjust or revoke these at any time.',
                  style: const TextStyle(fontSize: 13, color: H.muted),
                ),
                _mint(
                  Text(
                    '${values.where((v) => v).length} metrics selected · Save to apply',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ]),
            ),
          ),
          const Heading('Aggregate Consistency Data', size: 19),
          ...List.generate(
            3,
            (i) => Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      [
                        'Habit completion rate',
                        'Completed workout count',
                        'Active days',
                      ][i],
                      style: H.serif(20),
                    ),
                    value: values[i],
                    onChanged: (v) => setState(() => values[i] = v),
                  ),
                  Text(
                    [
                      'Shares your weekly overall habit completion percentage. Specific habit names and times remain private.',
                      'Shares the total number of workout sessions logged during the week. Exercise names, weights, and sets are never shared.',
                      'Shares the number of days with recorded movement in the week.',
                    ][i],
                    style: const TextStyle(fontSize: 13, color: H.muted),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      const Icon(Icons.lock_outline, size: 14, color: H.muted),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          [
                            'Habit names and times stay private',
                            'Reps and weights stay private',
                            'Detailed activity logs stay private',
                          ][i],
                          style: const TextStyle(fontSize: 11, color: H.muted),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Panel(
            color: H.sage,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                const Heading(
                  'Weight, phone number, workout details and saved summaries stay private.',
                  eyebrow: 'Privacy',
                  size: 23,
                ),
                const Text(
                  'Only the three aggregate metrics above can be shared. Your detailed records remain private.',
                  style: TextStyle(fontSize: 13, color: H.muted),
                ),
              ]),
            ),
          ),
          ActionButton(
            'Save sharing preferences',
            icon: Icons.check,
            onPressed: () {
              widget.s.updateSharing(peer.id, values);
              toast(context, 'Sharing preferences saved for ${peer.name}');
            },
          ),
          ActionButton('Cancel', secondary: true, onPressed: widget.s.back),
        ]),
      ),
    );
  }
}

class _PeerProgress extends StatelessWidget {
  const _PeerProgress(this.s);
  final HealthState s;
  Future<void> action(BuildContext context, String value) async {
    final peer = s.selectedPeer;
    if (value == 'Report') {
      String reason = 'Unwanted contact';
      final report = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
          builder: (c, update) => AlertDialog(
            title: Text('Report ${peer.name}', style: H.serif(23)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Choose a reason. This report is recorded locally in the preview.',
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: reason,
                  isExpanded: true,
                  items:
                      [
                            'Unwanted contact',
                            'Inappropriate behavior',
                            'Other concern',
                          ]
                          .map(
                            (r) => DropdownMenuItem(
                              value: r,
                              child: Text(
                                r,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          )
                          .toList(),
                  onChanged: (v) => update(() => reason = v!),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Submit report'),
              ),
            ],
          ),
        ),
      );
      if (report == true && context.mounted) {
        final reports = _reports[s] ??= <String, String>{};
        reports[peer.id] = reason;
        s.changed();
        toast(
          context,
          'Report submitted locally: $reason. No report was sent to a server.',
        );
      }
      return;
    }
    if (await confirm(
      context,
      '$value ${peer.name}?',
      value == 'Block'
          ? 'This peer will leave your connections and your sharing will stop.'
          : 'Your connection and sharing preferences will be removed.',
      action: value,
    )) {
      s.disconnectPeer(peer, block: value == 'Block');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = s.selectedPeer;
    return HealthShell(
      state: s,
      title: 'Peer Profile',
      section: 'Peers',
      showBack: true,
      action: PopupMenuButton<String>(
        tooltip: 'Peer options',
        onSelected: (v) => action(context, v),
        itemBuilder: (_) => ['Remove', 'Block', 'Report']
            .map((label) => PopupMenuItem(value: label, child: Text(label)))
            .toList(),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          Panel(
            child: Row(
              children: [
                _peerAvatar(p, size: 68),
                const SizedBox(width: 18),
                Expanded(
                  child: Heading(
                    '${p.name}’s Progress',
                    size: 25,
                    subtitle: 'Connected Peer · Mutual Sharing',
                  ),
                ),
              ],
            ),
          ),
          _mint(
            const Heading(
              'Viewing: 26 Oct – 1 Nov 2026 · IST',
              size: 16,
              subtitle: 'Weekly cadence aggregates in Indian Standard Time. Sample peer records.',
            ),
            color: H.sage,
          ),
          if (_reports[s]?[p.id] != null)
            Note(
              'Report submitted locally: ${_reports[s]![p.id]}. No report was sent to a server.',
            ),
          ...List.generate(
            3,
            (i) => Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: gap([
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 17,
                        backgroundColor: H.mint,
                        child: Icon(
                          [
                            Icons.spa_outlined,
                            Icons.fitness_center,
                            Icons.directions_walk,
                          ][i],
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _sharingLabels[i],
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                      Badge(p.received[i] ? 'Shared' : 'Private'),
                    ],
                  ),
                  if (p.received[i]) ...[
                    Text(
                      ['75%', '3', '5 / 7'][i],
                      style: const TextStyle(
                        fontSize: 38,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (i == 0)
                      LinearProgressIndicator(
                        value: .75,
                        minHeight: 7,
                        backgroundColor: H.sage,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    Text(
                      [
                        'Shared aggregate · Weekly habit consistency',
                        'Completed workout sessions this week',
                        'Days with recorded activity this week',
                      ][i],
                      style: const TextStyle(fontSize: 13),
                    ),
                    const Text(
                      'High-level consistency indicator · Sample data',
                      style: TextStyle(fontSize: 11, color: H.muted),
                    ),
                  ] else ...[
                    const Badge('Not shared', color: H.muted),
                    Text(
                      '${p.name} has chosen not to share this metric.',
                      style: const TextStyle(fontSize: 13, color: H.muted),
                    ),
                  ],
                ]),
              ),
            ),
          ),
          const Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Heading('Body Weight & Measurements', size: 20),
                SizedBox(height: 14),
                Badge('Not shared', color: H.muted),
                SizedBox(height: 14),
                Text(
                  'Body weight and detailed measurements are always private.',
                  style: TextStyle(fontSize: 13, color: H.muted),
                ),
              ],
            ),
          ),
          const Note(
            'Private boundaries\nDetailed exercise logs, sets, reps, phone numbers, weight, and saved summaries are never accessible to peers.',
            icon: Icons.shield_outlined,
          ),
          ActionButton(
            'Manage what I share',
            secondary: true,
            onPressed: () => s.go('sharing'),
          ),
        ]),
      ),
    );
  }
}

class _Settings extends StatefulWidget {
  const _Settings(this.s);
  final HealthState s;
  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  Future<void> edit() async {
    final controller = TextEditingController(text: widget.s.displayName);
    final form = GlobalKey<FormState>();
    final value = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Edit profile', style: H.serif(23)),
        content: Form(
          key: form,
          child: Field(
            'Display name',
            controller: controller,
            validator: (v) => v == null || v.trim().isEmpty
                ? 'Enter your name'
                : v.trim().length > 40
                ? 'Use 40 characters or fewer'
                : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(c, controller.text.trim());
              }
            },
            child: const Text('Save profile'),
          ),
        ],
      ),
    );
    if (value != null) {
      widget.s.displayName = value;
      widget.s.changed();
      setState(() {});
    }
  }

  Widget row(IconData icon, String label, String subtitle, VoidCallback tap) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: CircleAvatar(
          radius: 18,
          backgroundColor: H.mint,
          child: Icon(icon, color: H.green, size: 19),
        ),
        title: Text(
          label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(fontSize: 11, color: H.muted),
        ),
        trailing: const Icon(Icons.chevron_right, size: 19),
        onTap: tap,
      );
  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return HealthShell(
      state: s,
      title: 'Profile and Settings',
      showBack: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          Panel(
            child: Column(
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 32,
                      backgroundColor: H.mint,
                      child: Text(
                        s.displayName.isEmpty ? 'A' : s.displayName[0],
                        style: H.serif(27),
                      ),
                    ),
                    const SizedBox(width: 15),
                    Expanded(
                      child: Heading(
                        s.displayName,
                        size: 25,
                        subtitle: s.maskedPhone,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: edit,
                      icon: const Icon(Icons.edit_outlined, size: 14),
                      label: const Text('Edit', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _mint(
                  const Text(
                    'Sattvic Rhythm Profile · Local preview',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: gap([
                const Heading(
                  'Regional Standards',
                  size: 22,
                  subtitle: 'Habit and movement records use Indian Standard Time and Indian metric conventions.',
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _mint(
                        const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.straighten, size: 18),
                            SizedBox(height: 8),
                            Text(
                              'Indian Metric',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(height: 6),
                            Text(
                              'mL, L, kg, km',
                              style: TextStyle(fontSize: 11, color: H.muted),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _mint(
                        const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.schedule, size: 18),
                            SizedBox(height: 8),
                            Text(
                              'IST · UTC+05:30',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(height: 6),
                            Text(
                              'Indian Standard Time',
                              style: TextStyle(fontSize: 11, color: H.muted),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ]),
            ),
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ACCOUNT SECURITY',
                  style: TextStyle(
                    fontSize: 10,
                    color: H.muted,
                    letterSpacing: .6,
                  ),
                ),
                const SizedBox(height: 8),
                row(
                  Icons.password,
                  'Change password',
                  'Update your sign-in password',
                  () => s.go('change-password'),
                ),
              ],
            ),
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'PREFERENCES & NOTIFICATIONS',
                  style: TextStyle(
                    fontSize: 10,
                    color: H.muted,
                    letterSpacing: .6,
                  ),
                ),
                const SizedBox(height: 8),
                row(
                  Icons.notifications_active_outlined,
                  'Reminders',
                  '${s.habits.where((h) => h.reminder && !h.archived).length} active · Schedule and device settings',
                  () => s.go('reminders'),
                ),
              ],
            ),
          ),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'TRUST & SUPPORT',
                  style: TextStyle(
                    fontSize: 10,
                    color: H.muted,
                    letterSpacing: .6,
                  ),
                ),
                const SizedBox(height: 8),
                row(
                  Icons.support_agent,
                  'Contact administrator',
                  'Assistance with account access',
                  () => showDialog<void>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: Text(
                        'Contact your administrator',
                        style: H.serif(23),
                      ),
                      content: const Text(
                        'Contact the administrator who invited you for account help. This local preview does not send a support request.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(c),
                          child: const Text('Got it'),
                        ),
                      ],
                    ),
                  ),
                ),
                row(
                  Icons.shield_outlined,
                  'Privacy information',
                  'Sharing choices and private records',
                  () => s.go('privacy'),
                ),
              ],
            ),
          ),
          Panel(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.logout, color: Color(0xFF9B3D37)),
              title: const Text(
                'Log out',
                style: TextStyle(
                  color: Color(0xFF9B3D37),
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: const Text(
                'Leave this local preview session',
                style: TextStyle(fontSize: 11, color: H.muted),
              ),
              trailing: const Icon(
                Icons.arrow_forward,
                color: Color(0xFF9B3D37),
              ),
              onTap: () async {
                if (await confirm(
                  context,
                  'Log out?',
                  'You can return through the sign-in screen.',
                  action: 'Log out',
                )) {
                  s.logout();
                }
              },
            ),
          ),
          const Center(
            child: Text(
              'FitTribe · A steady daily rhythm',
              style: TextStyle(fontSize: 11, color: H.muted),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Reminders extends StatefulWidget {
  const _Reminders(this.s);
  final HealthState s;
  @override
  State<_Reminders> createState() => _RemindersState();
}

class _RemindersState extends State<_Reminders> {
  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return HealthShell(
      state: s,
      title: 'Reminders',
      showBack: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: gap([
          const Heading(
            'A gentle nudge',
            eyebrow: 'REMINDERS',
            subtitle: 'Set a little space aside for your daily practice.',
          ),
          const Note('Reminders appear while the app is open'),
          if (!kIsWeb)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: gap([
                  const Badge(
                    'Permission denied · sample state',
                    color: H.apricot,
                  ),
                  const Heading(
                    'Notifications need permission',
                    size: 24,
                    subtitle: 'Review this app’s notification settings on your device.',
                  ),
                  ActionButton(
                    'Open device settings',
                    secondary: true,
                    onPressed: () async {
                      try {
                        await const MethodChannel('in_health/settings')
                            .invokeMethod<void>('openNotificationSettings');
                      } on PlatformException {
                        if (context.mounted) {
                          toast(
                            context,
                            'Open Android Settings → Apps → FitTribe → Notifications.',
                          );
                        }
                      } on MissingPluginException {
                        if (context.mounted) {
                          toast(
                            context,
                            'Device settings are unavailable on this platform.',
                          );
                        }
                      }
                    },
                  ),
                ]),
              ),
            ),
          const Note(
            'Local preview: reminder preferences are editable, but notification delivery and permission status are not connected. No reminders are scheduled outside this app.',
          ),
          ...s.habits
              .where((h) => !h.archived)
              .map(
                (h) => Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          h.name,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        subtitle: Text(
                          h.days.length == 7
                              ? 'Every day'
                              : '${h.days.length} days a week',
                          style: const TextStyle(fontSize: 12),
                        ),
                        value: h.reminder,
                        onChanged: (v) {
                          h.reminder = v;
                          s.changed();
                          setState(() {});
                        },
                      ),
                      if (h.reminder)
                        OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showTimePicker(
                              context: context,
                              initialTime: const TimeOfDay(hour: 8, minute: 0),
                            );
                            if (picked != null && context.mounted) {
                              h.time = picked.format(context);
                              s.changed();
                              setState(() {});
                            }
                          },
                          icon: const Icon(Icons.schedule, size: 18),
                          label: Text('${h.time} IST'),
                        ),
                    ],
                  ),
                ),
              ),
          const Note(
            'Weekly summaries are never generated automatically. You choose when to generate and save each one.',
          ),
        ]),
      ),
    );
  }
}

class _ChangePassword extends StatefulWidget {
  const _ChangePassword(this.s);
  final HealthState s;
  @override
  State<_ChangePassword> createState() => _ChangePasswordState();
}

class _ChangePasswordState extends State<_ChangePassword> {
  final form = GlobalKey<FormState>();
  final current = TextEditingController();
  final password = TextEditingController();
  final repeat = TextEditingController();
  bool visible = false;
  @override
  void dispose() {
    current.dispose();
    password.dispose();
    repeat.dispose();
    super.dispose();
  }

  Widget field(
    String label,
    TextEditingController controller,
    FormFieldValidator<String> validator,
  ) => TextFormField(
    controller: controller,
    obscureText: !visible,
    enableSuggestions: false,
    autocorrect: false,
    decoration: InputDecoration(labelText: label),
    validator: validator,
  );
  @override
  Widget build(BuildContext context) => HealthShell(
    state: widget.s,
    title: 'Change password',
    showBack: true,
    child: AdaptiveColumns(
      main: Panel(
        child: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: gap([
              const Heading(
                'Keep your account yours',
                subtitle: 'Choose a password you haven’t used elsewhere.',
              ),
              field(
                'Current password',
                current,
                (v) => v == null || v.isEmpty
                    ? 'Enter your current password'
                    : null,
              ),
              field('New password', password, (v) {
                if (v == null || v.length < 8) {
                  return 'Use at least 8 characters';
                }
                if (!RegExp(r'[A-Za-z]').hasMatch(v) ||
                    !RegExp(r'[0-9]').hasMatch(v)) {
                  return 'Include letters and a number';
                }
                if (v == current.text) return 'Choose a different password';
                return null;
              }),
              field(
                'Confirm new password',
                repeat,
                (v) => v != password.text ? 'Passwords do not match' : null,
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'Show passwords',
                  style: TextStyle(fontSize: 13),
                ),
                value: visible,
                onChanged: (v) => setState(() => visible = v!),
              ),
              ActionButton(
                'Update password',
                onPressed: () {
                  if (!form.currentState!.validate()) return;
                  current.clear();
                  password.clear();
                  repeat.clear();
                  toast(
                    context,
                    'Validation passed. This preview does not store or change credentials.',
                  );
                },
              ),
            ]),
          ),
        ),
      ),
      side: const Note(
        'This is a local form preview. Your current password is not verified, and no credentials are stored or sent to a server.',
        icon: Icons.lock_outline,
      ),
    ),
  );
}

class _Privacy extends StatelessWidget {
  const _Privacy(this.s);
  final HealthState s;
  @override
  Widget build(BuildContext context) => HealthShell(
    state: s,
    title: 'Privacy',
    showBack: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: gap([
        const Heading(
          'Wellbeing is personal',
          eyebrow: 'YOUR PRIVACY',
          subtitle: 'You decide who sees your progress.',
        ),
        const Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Heading('Share only what feels right', size: 24),
              SizedBox(height: 16),
              Text(
                'Peer sharing starts off. You can enable habit consistency, workout count, and active days independently for each connected peer.',
              ),
              SizedBox(height: 18),
              Note(
                'Your weight, phone number, workout details, and weekly summaries are never shared with peers.',
                icon: Icons.lock_outline,
              ),
            ],
          ),
        ),
        const Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Heading('About this preview', size: 24),
              SizedBox(height: 15),
              Text(
                'FitTribe currently runs on sample data and local session state. No account, health record, invitation, or report is sent to a backend. Changes reset when the app restarts.',
              ),
              SizedBox(height: 15),
              Text(
                'A production privacy policy, account controls, and retention information will be provided when the connected service is available.',
                style: TextStyle(color: H.muted, fontSize: 13),
              ),
            ],
          ),
        ),
        ActionButton(
          'Review peer sharing',
          secondary: true,
          onPressed: () => s.go('peers'),
        ),
      ]),
    ),
  );
}
