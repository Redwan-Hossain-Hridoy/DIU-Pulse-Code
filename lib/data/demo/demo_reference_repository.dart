import '../../core/services/app_update.dart';
import '../../core/errors/app_exception.dart';
import '../models/event.dart';
import '../models/organizer_page.dart';
import '../models/profile.dart';
import '../models/reference.dart';
import '../repositories/reference_repository.dart';
import 'demo_store.dart';

class DemoReferenceRepository implements ReferenceRepository {
  DemoReferenceRepository(this._s);

  final DemoStore _s;

  @override
  Future<ReferenceData> load() async {
    await _s.latency(150);
    return _s.reference;
  }

  @override
  Future<AppLimits> limits() async => _s.limits;

  @override
  Future<UpdateConfig?> updateConfig() async => UpdateConfig.fromConfig(_s.config);

  @override
  Future<List<Organizer>> organizerSummaries() async {
    await _s.latency(200);
    return [
      for (final o in _s.organizers)
        Organizer(
          id: o.id,
          name: o.name,
          type: o.type,
          isActive: o.isActive,
          adminCount: _s.accounts.values
              .where((a) => a.profile.role == UserRole.admin && a.profile.organizerId == o.id)
              .length,
          activeEventCount: _s.activeEventCount(o.id),
        ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  @override
  Future<void> addOrganizer(String name, OrganizerType type) async {
    await _s.latency();
    final n = name.trim();
    if (_s.organizers.any((o) => o.name.toLowerCase() == n.toLowerCase())) {
      throw const AppException('That name already exists.');
    }
    _s.organizers.add(Organizer(id: _s.newId('org'), name: n, type: type));
    _s.notify('organizers');
  }

  @override
  Future<void> addCategory(String name) async {
    await _s.latency();
    final n = name.trim();
    if (_s.categories.any((c) => c.name.toLowerCase() == n.toLowerCase())) {
      throw const AppException('That name already exists.');
    }
    _s.categories.add(Category(id: _s.newId('cat'), name: n));
    _s.notify('categories');
  }

  @override
  Future<int> categoryActiveEvents(String categoryId) async {
    await _s.latency(150);
    return _s.events.values
        .where((e) =>
            e.categoryId == categoryId &&
            (e.status == EventStatus.draft ||
                ((e.status == EventStatus.published || e.status == EventStatus.postponed) && !e.hasEnded)))
        .length;
  }

  @override
  Future<void> deleteCategory(String categoryId) async {
    await _s.latency();
    final c = _s.categories.firstWhere((x) => x.id == categoryId);
    if (c.isSystem) throw const AppException('"Others" cannot be deleted.');
    final others = _s.categories.firstWhere((x) => x.isSystem);
    for (final e in _s.events.values.where((e) => e.categoryId == categoryId).toList()) {
      _s.events[e.id] = e.copyWith(categoryId: others.id, categoryName: others.name);
    }
    _s.categories.removeWhere((x) => x.id == categoryId);
    _s.notify('categories');
  }

  // ── Organizer pages (CR-03.5) ──────────────────────────────────────

  @override
  String logoUrl(String path) => path;

  OrganizerPage _page(String id) {
    final o = _s.organizers.firstWhere((x) => x.id == id, orElse: () => throw const AppException('This organizer no longer exists.'));
    final saved = _s.bag['orgPage.$id'];
    if (saved is OrganizerPage) {
      return OrganizerPage(
        id: o.id,
        name: o.name,
        type: o.type,
        description: saved.description,
        logoPath: saved.logoPath,
        links: saved.links,
        contacts: saved.contacts,
      );
    }
    // The demo Computer and Programming Club has a full page.
    if (o.name == 'Computer and Programming Club') {
      return OrganizerPage(
        id: o.id,
        name: o.name,
        type: o.type,
        description: 'The programming community of DIU: contests, workshops and hackathons. '
            'Questions? Write to cpc@diu.edu.bd or visit diu.edu.bd.',
        links: const [
          OrganizerLink(label: 'Facebook page', url: 'https://facebook.com/diucpc'),
          OrganizerLink(label: 'WhatsApp group', url: 'https://chat.whatsapp.com/DemoGroup123'),
          OrganizerLink(label: 'Website', url: 'https://cpc.daffodilvarsity.edu.bd'),
        ],
        contacts: const [
          OrganizerContact(name: 'Club Office', position: 'Official contact', email: 'cpc@diu.edu.bd'),
        ],
      );
    }
    return OrganizerPage(id: o.id, name: o.name, type: o.type);
  }

  @override
  Future<OrganizerPage> organizerPage(String organizerId) async {
    await _s.latency(200);
    return _page(organizerId);
  }

  @override
  Future<void> saveOrganizerProfile(String organizerId, OrganizerProfileInput input) async {
    await _s.latency(400);
    final me = _s.currentProfile;
    if (me == null || !(me.isSuperAdmin || (me.isAdmin && me.organizerId == organizerId))) {
      throw const AppException("Only this organizer's admins and Super Admins can edit its page.");
    }
    if (input.description.trim().length > 500) {
      throw const AppException('The description can have at most 500 characters.');
    }
    if (input.links.length > 10) throw const AppException('An organizer page can have at most 10 links.');
    if (input.contacts.length > 3) throw const AppException('An organizer page can have at most 3 contact persons.');
    for (var i = 0; i < input.contacts.length; i++) {
      final c = input.contacts[i];
      if (c.hasDetails && !(i < input.consented.length && input.consented[i])) {
        throw AppException('Tick the agreement for ${c.name} before showing a mobile number or email.');
      }
    }
    final old = _page(organizerId);
    _s.bag['orgPage.$organizerId'] = OrganizerPage(
      id: organizerId,
      name: old.name,
      type: old.type,
      description: input.description.trim(),
      logoPath: input.newLogoPath ?? (input.removeLogo ? null : old.logoPath),
      links: input.links,
      contacts: input.contacts,
    );
    _s.notify('organizers');
  }

  @override
  Future<void> renameOrganizer(String organizerId, String name, OrganizerType type) async {
    await _s.latency();
    if (!(_s.currentProfile?.isSuperAdmin ?? false)) {
      throw const AppException('Only Super Admins can change the name or type.');
    }
    final i = _s.organizers.indexWhere((o) => o.id == organizerId);
    final o = _s.organizers[i];
    _s.organizers[i] = Organizer(id: o.id, name: name.trim(), type: type, isActive: o.isActive);
    for (final e in _s.events.values.where((e) => e.organizerId == organizerId).toList()) {
      _s.events[e.id] = e.copyWith(organizerName: name.trim(), organizerType: type);
    }
    _s.notify('organizers');
  }
}
