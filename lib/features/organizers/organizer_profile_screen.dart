import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/utils/links.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../data/models/organizer_page.dart';
import '../../data/models/profile.dart';
import '../../state/providers.dart';
import '../../state/session.dart';
import 'logo_crop_screen.dart';
import 'organizer_page_screen.dart';

/// CR-03.5.4 – Edit profile: logo, description, links (add, edit, delete,
/// drag to reorder) and contact persons. Name and type only for Super
/// Admins (CR-03.5.4.5). **Preview** shows the page before saving.
class OrganizerProfileScreen extends ConsumerStatefulWidget {
  const OrganizerProfileScreen({super.key, required this.page});

  final OrganizerPage page;

  @override
  ConsumerState<OrganizerProfileScreen> createState() => _OrganizerProfileScreenState();
}

class _LinkRow {
  _LinkRow(String label, String url)
      : label = TextEditingController(text: label),
        url = TextEditingController(text: url);

  final TextEditingController label;
  final TextEditingController url;
  final key = UniqueKey();

  void dispose() {
    label.dispose();
    url.dispose();
  }
}

class _ContactRow {
  _ContactRow(OrganizerContact c)
      : name = TextEditingController(text: c.name),
        position = TextEditingController(text: c.position ?? ''),
        department = TextEditingController(text: c.department ?? ''),
        mobile = TextEditingController(text: c.mobile ?? ''),
        email = TextEditingController(text: c.email ?? ''),
        consent = c.hasDetails;

  final TextEditingController name, position, department, mobile, email;
  bool consent;

  bool get hasDetails => mobile.text.trim().isNotEmpty || email.text.trim().isNotEmpty;

  void dispose() {
    for (final c in [name, position, department, mobile, email]) {
      c.dispose();
    }
  }
}

class _OrganizerProfileScreenState extends ConsumerState<OrganizerProfileScreen> {
  late final _name = TextEditingController(text: widget.page.name);
  late OrganizerType _type = widget.page.type;
  late final _description = TextEditingController(text: widget.page.description);
  late final _links = [for (final l in widget.page.links) _LinkRow(l.label, l.url)];
  late final _contacts = [for (final c in widget.page.contacts) _ContactRow(c)];
  String? _newLogo;
  bool _removeLogo = false;
  bool _saving = false;
  bool _tried = false;

  @override
  void initState() {
    super.initState();
    for (final c in [_name, _description]) {
      c.addListener(_changed);
    }
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    for (final l in _links) {
      l.dispose();
    }
    for (final c in _contacts) {
      c.dispose();
    }
    super.dispose();
  }

  // ── Checks (same as save_organizer_profile) ──────────────────────────

  static String? cleanMobile(String v) {
    var m = v.replaceAll(RegExp(r'[\s-]'), '');
    if (m.startsWith('+880')) m = m.substring(3);
    if (m.startsWith('880') && m.length == 13) m = m.substring(2);
    return m;
  }

  String? _linkLabelError(_LinkRow l) {
    final n = l.label.text.trim().runes.length;
    if (n < 2) return 'Add a label (2–40 characters), e.g. "Facebook page"';
    if (n > 40) return 'Use at most 40 characters (now $n)';
    return null;
  }

  String? _linkUrlError(_LinkRow l) {
    final c = LinkRules.check(l.url.text, maxChars: 500);
    if (c.isEmpty) return 'Add the link';
    return c.error;
  }

  String? _contactError(_ContactRow c, String field) {
    switch (field) {
      case 'name':
        final n = c.name.text.trim().runes.length;
        return n < 2 ? 'Add the name' : (n > 80 ? 'Use at most 80 characters' : null);
      case 'mobile':
        final m = c.mobile.text.trim();
        if (m.isEmpty) return null;
        return RegExp(r'^01[3-9]\d{8}$').hasMatch(cleanMobile(m)!) ? null : 'Use the form 01XXXXXXXXX';
      case 'email':
        final e = c.email.text.trim();
        if (e.isEmpty) return null;
        return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(e) ? null : 'Enter a valid email address';
      case 'consent':
        return c.hasDetails && !c.consent ? 'Tick the agreement to show the mobile number or email' : null;
    }
    return null;
  }

  bool get _valid {
    if (_description.text.trim().runes.length > 500) return false;
    if (_isSuper && _name.text.trim().length < 2) return false;
    for (final l in _links) {
      if (_linkLabelError(l) != null || _linkUrlError(l) != null) return false;
    }
    for (final c in _contacts) {
      for (final f in const ['name', 'mobile', 'email', 'consent']) {
        if (_contactError(c, f) != null) return false;
      }
    }
    return true;
  }

  bool get _isSuper => ref.read(currentProfileProvider)?.isSuperAdmin ?? false;

  OrganizerPage get _draft => OrganizerPage(
        id: widget.page.id,
        name: _isSuper ? _name.text.trim() : widget.page.name,
        type: _isSuper ? _type : widget.page.type,
        description: _description.text.trim(),
        logoPath: _removeLogo ? null : widget.page.logoPath,
        links: [
          for (final l in _links)
            OrganizerLink(label: l.label.text.trim(), url: LinkRules.clean(l.url.text) ?? l.url.text.trim()),
        ],
        contacts: [
          for (final c in _contacts)
            OrganizerContact(
              name: c.name.text.trim(),
              position: c.position.text.trim().isEmpty ? null : c.position.text.trim(),
              department: c.department.text.trim().isEmpty ? null : c.department.text.trim(),
              mobile: c.mobile.text.trim().isEmpty ? null : cleanMobile(c.mobile.text.trim()),
              email: c.email.text.trim().isEmpty ? null : c.email.text.trim().toLowerCase(),
            ),
        ],
      );

  Future<void> _pickLogo() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, requestFullMetadata: false);
    if (f == null || !mounted) return;
    // P2-2 (your decision): the Admin chooses the square.
    final cropped = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => LogoCropScreen(path: f.path)));
    if (cropped == null || !mounted) return;
    setState(() {
      _newLogo = cropped;
      _removeLogo = false;
    });
  }

  void _preview() => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => GradientScaffold(
          title: 'Preview',
          body: Column(children: [
            Container(
              width: double.infinity,
              color: AppColors.warning.withValues(alpha: 0.15),
              padding: const EdgeInsets.all(10),
              child: const Text('Preview – this is how everyone sees the page. Nothing is saved yet.',
                  textAlign: TextAlign.center),
            ),
            Expanded(child: _PreviewWithLogo(page: _draft, localLogo: _newLogo)),
          ]),
        ),
      ));

  Future<void> _save() async {
    setState(() => _tried = true);
    if (!_valid) {
      Haptics.error();
      showSnack(context, 'Some fields need a fix — see the marked fields', error: true);
      return;
    }
    setState(() => _saving = true);
    final repo = ref.read(referenceRepositoryProvider);
    final d = _draft;
    try {
      if (_isSuper && (d.name != widget.page.name || d.type != widget.page.type)) {
        await repo.renameOrganizer(widget.page.id, d.name, d.type);
      }
      await repo.saveOrganizerProfile(
        widget.page.id,
        OrganizerProfileInput(
          description: d.description,
          links: d.links,
          contacts: d.contacts,
          consented: [for (final c in _contacts) c.consent],
          newLogoPath: _newLogo,
          removeLogo: _removeLogo,
        ),
      );
      ref.invalidate(referenceDataProvider);
      ref.invalidate(organizerPageProvider(widget.page.id));
      Haptics.success();
      if (!mounted) return;
      showSnack(context, 'Profile saved.', success: true);
      Navigator.of(context).pop();
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isSuper = _isSuper;
    final descLen = _description.text.trim().runes.length;
    String? show(String? e) => _tried ? e : null;

    return GradientScaffold(
      title: 'Edit profile',
      actions: [TextButton(onPressed: _preview, child: const Text('Preview'))],
      body: ListView(
        // A short form: everything is built, so marked fields can be found.
        cacheExtent: 100000,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        children: [
          Row(children: [
            OrganizerLogo(page: _draft, size: 72, localPath: _newLogo),
            const SizedBox(width: 14),
            Expanded(
              child: Wrap(spacing: 4, runSpacing: 4, children: [
                OutlinedButton.icon(
                  onPressed: _pickLogo,
                  icon: const Icon(LucideIcons.image, size: 18),
                  label: Text(widget.page.logoPath == null && _newLogo == null ? 'Choose logo' : 'Change logo'),
                ),
                if ((widget.page.logoPath != null && !_removeLogo) || _newLogo != null)
                  TextButton(
                    onPressed: () => setState(() {
                      _newLogo = null;
                      _removeLogo = true;
                    }),
                    child: const Text('Remove logo'),
                  ),
              ]),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 12),
            child: Text('The logo is cut to a square from the middle of the picture (512 × 512).',
                style: TextStyle(fontSize: 12, color: p.mutedText)),
          ),
          if (isSuper) ...[
            AppTextField(controller: _name, label: 'Name', maxLength: 100, errorText: show(
                _name.text.trim().length < 2 ? 'Add the name' : null)),
            const SizedBox(height: 8),
            const FieldLabel('Type'),
            Wrap(spacing: 8, children: [
              for (final t in OrganizerType.values)
                ChoiceChip(
                  label: Text(t.label),
                  selected: _type == t,
                  onSelected: (_) => setState(() => _type = t),
                ),
            ]),
            const SizedBox(height: 14),
          ] else
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('Only Super Admins can change the name and type.',
                  style: TextStyle(fontSize: 12.5, color: p.mutedText)),
            ),
          AppTextField(
            controller: _description,
            label: 'About (optional)',
            hint: 'What the club does, who can join… Links, emails and phone numbers become clickable.',
            maxLines: 6,
            minLines: 3,
            maxLength: 500,
            showCounter: true,
            errorText: descLen > 500 ? 'Use at most 500 characters (now $descLen)' : null,
          ),
          const SizedBox(height: 16),
          FieldLabel('Links (${_links.length} of 10)',
              info: 'Facebook page, WhatsApp group, Telegram channel, YouTube, website… Any common form works, '
                  'e.g. chat.whatsapp.com/… or t.me/…. Long-press and drag to reorder.'),
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            onReorder: (from, to) => setState(() {
              final x = _links.removeAt(from);
              _links.insert(to > from ? to - 1 : to, x);
            }),
            children: [
              for (var i = 0; i < _links.length; i++)
                ReorderableDelayedDragStartListener(
                  key: _links[i].key,
                  index: i,
                  child: Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 14, right: 8),
                          child: Icon(OrganizerLink.iconFor(LinkRules.clean(_links[i].url.text) ?? '')),
                        ),
                        Expanded(
                          child: Column(children: [
                            TextField(
                              controller: _links[i].label,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                labelText: 'Label',
                                hintText: 'e.g. Facebook page',
                                errorText: show(_linkLabelError(_links[i])),
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _links[i].url,
                              keyboardType: TextInputType.url,
                              autocorrect: false,
                              onChanged: (_) => setState(() {}),
                              decoration: InputDecoration(
                                labelText: 'Link',
                                hintText: 'facebook.com/yourclub',
                                errorText: show(_linkUrlError(_links[i])) ??
                                    LinkRules.check(_links[i].url.text, maxChars: 500).error,
                                errorMaxLines: 3,
                                helperText: LinkRules.clean(_links[i].url.text) == null
                                    ? null
                                    : 'Opens: ${LinkRules.clean(_links[i].url.text)}',
                                helperMaxLines: 2,
                              ),
                            ),
                          ]),
                        ),
                        IconButton(
                          tooltip: 'Delete link',
                          icon: const Icon(LucideIcons.trash2),
                          onPressed: () => setState(() => _links.removeAt(i).dispose()),
                        ),
                      ]),
                    ),
                  ),
                ),
            ],
          ),
          if (_links.length < 10)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _links.add(_LinkRow('', ''))),
                icon: const Icon(LucideIcons.link2),
                label: const Text('Add link'),
              ),
            ),
          const SizedBox(height: 16),
          FieldLabel('Contact persons (${_contacts.length} of 3)',
              info: 'Where possible, use official club contacts (club email, club phone) instead of personal ones.'),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Tip: use the club\'s official email and phone where possible.',
                style: TextStyle(fontSize: 12.5, color: p.mutedText)),
          ),
          for (var i = 0; i < _contacts.length; i++) _contactCard(i, show),
          if (_contacts.length < 3)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _contacts.add(_ContactRow(const OrganizerContact(name: '')))),
                icon: const Icon(LucideIcons.userPlus),
                label: const Text('Add contact person'),
              ),
            ),
        ],
      ),
      bottomNavigationBar: StickyBottomBar(
        child: BusyButton(label: 'Save profile', icon: LucideIcons.check, busy: _saving, onPressed: _save),
      ),
    );
  }

  Widget _contactCard(int i, String? Function(String?) show) {
    final c = _contacts[i];
    Widget field(TextEditingController ctl, String label, {String? error, TextInputType? type, String? hint}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: TextField(
            controller: ctl,
            keyboardType: type,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: label, hintText: hint, errorText: error),
          ),
        );
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Contact ${i + 1}', style: const TextStyle(fontWeight: FontWeight.w700))),
            IconButton(
              tooltip: 'Delete contact',
              icon: const Icon(LucideIcons.trash2),
              onPressed: () => setState(() => _contacts.removeAt(i).dispose()),
            ),
          ]),
          field(c.name, 'Name', error: show(_contactError(c, 'name'))),
          field(c.position, 'Position (optional)', hint: 'e.g. Communication Secretary'),
          field(c.department, 'Department or wing (optional)'),
          field(c.mobile, 'Mobile (optional)',
              type: TextInputType.phone, hint: '01XXXXXXXXX', error: _contactError(c, 'mobile')),
          field(c.email, 'Email (optional)', type: TextInputType.emailAddress, error: _contactError(c, 'email')),
          if (c.hasDetails)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: c.consent,
              onChanged: (v) => setState(() => c.consent = v ?? false),
              title: const Text('This person agreed to show these details to everyone using DIU Pulse.'),
              subtitle: show(_contactError(c, 'consent')) == null
                  ? null
                  : Text(_contactError(c, 'consent')!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
        ]),
      ),
    );
  }
}

/// Preview with a picked logo that is not saved yet.
class _PreviewWithLogo extends StatelessWidget {
  const _PreviewWithLogo({required this.page, this.localLogo});

  final OrganizerPage page;
  final String? localLogo;

  @override
  Widget build(BuildContext context) => OrganizerPageView(
        page: localLogo == null
            ? page
            : OrganizerPage(
                id: page.id,
                name: page.name,
                type: page.type,
                description: page.description,
                logoPath: localLogo,
                links: page.links,
                contacts: page.contacts,
              ),
        preview: true,
      );
}
