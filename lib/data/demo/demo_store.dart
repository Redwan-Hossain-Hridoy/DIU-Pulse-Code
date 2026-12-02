import 'dart:async';

import '../../core/utils/formatters.dart';
import '../models/admin.dart';
import '../models/engagement.dart';
import '../models/event.dart';
import '../models/profile.dart';
import '../models/reference.dart';
import 'demo_lists.dart';
import 'demo_notices.dart';

/// A demo account: the profile plus its password (demo mode only).
class DemoAccount {
  DemoAccount(this.profile, this.password);

  Profile profile;
  String password;
}

/// In-memory "database" for demo mode (B2.15). It lives as long as the app
/// runs in demo mode and never touches the network.
class DemoStore {
  DemoStore() {
    _seedReference();
    _seedAccounts();
    _seedEvents();
    notices.seed();
  }

  static const demoPassword = 'demo1234';
  static const demoCode = '123456';

  final departments = <Department>[];
  final organizers = <Organizer>[];
  final categories = <Category>[];
  final accounts = <String, DemoAccount>{}; // by email

  /// Events without per-person flags; see [eventFor].
  final events = <String, EventItem>{};
  /// Interested marks: eventId → profile id → when it was marked (CR-13).
  final interests = <String, Map<String, DateTime>>{};
  final reports = <ReportRecord>[];

  // Phase 3 (CR-03.6, CR-04.4, CR-05.3, CR-05.1.7): feedback per event and
  // person, organizer messages, announcements and the kept numbers.
  final feedback = <String, Map<String, FeedbackRecord>>{};
  final messages = <String, List<EventMessage>>{};
  final announcements = <({String title, String body, String? link, DateTime at})>[];
  final stats = <String, int>{}; // "yyyy-mm-dd|organizer|column" → count
  final keptRatings = <String, (int, int)>{}; // "yyyy-mm|organizer" → (sum, count)

  void count(String column, {String organizer = '-', int by = 1, DateTime? day}) {
    final d = DhakaTime.wall(day ?? DateTime.now().toUtc());
    final key = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}|$organizer|$column';
    stats[key] = (stats[key] ?? 0) + by;
  }

  /// Activity Log line (shared with the admin repository).
  void log(String action, String label, [Map<String, dynamic> details = const {}]) {
    final list = (bag['log'] ??= <ActivityEntry>[]) as List<ActivityEntry>;
    list.insert(
      0,
      ActivityEntry(
        id: DateTime.now().microsecondsSinceEpoch,
        action: action,
        actorName: currentProfile?.fullName,
        targetLabel: label,
        details: details,
        createdAt: DateTime.now().toUtc(),
      ),
    );
  }

  /// Alerts inbox, notification settings and follows (Stage 9).
  late final DemoNotices notices = DemoNotices(this);

  /// Generic per-feature storage used by the other demo repositories.
  final Map<String, Object?> bag = {};

  String? currentEmail;
  String? pendingEmail; // registered by code, profile not completed yet
  final _changes = StreamController<String>.broadcast();

  /// Emits a table name whenever demo data changes (imitates Realtime).
  Stream<String> get changes => _changes.stream;
  void notify(String table) => _changes.add(table);

  Profile? get currentProfile => accounts[currentEmail]?.profile;

  int _seq = 0;
  String newId(String prefix) => '$prefix-${DateTime.now().microsecondsSinceEpoch}-${_seq++}';

  void _seedReference() {
    for (var i = 0; i < demoDepartments.length; i++) {
      departments.add(Department(id: 'dep-$i', name: demoDepartments[i], sortOrder: i + 1));
    }
    for (var i = 0; i < demoClubs.length; i++) {
      organizers.add(Organizer(id: 'club-$i', name: demoClubs[i], type: OrganizerType.club));
    }
    for (var i = 0; i < demoInstitutes.length; i++) {
      organizers.add(Organizer(id: 'inst-$i', name: demoInstitutes[i], type: OrganizerType.institute));
    }
    for (var i = 0; i < demoCategories.length; i++) {
      final others = demoCategories[i] == 'Others';
      categories.add(Category(
        id: 'cat-$i',
        name: demoCategories[i],
        isSystem: others,
        sortOrder: others ? 999 : i + 1,
      ));
    }
  }

  Organizer organizerNamed(String name) => organizers.firstWhere((o) => o.name == name);
  Category categoryNamed(String name) => categories.firstWhere((c) => c.name == name);
  Department departmentNamed(String name) => departments.firstWhere((d) => d.name == name);

  void _seedAccounts() {
    final cse = departmentNamed('Computer Science & Engineering');
    final cpc = organizerNamed('Computer and Programming Club');
    final now = DateTime.now().toUtc();

    // CR-12: Users have only a name and an email; staff keep their details.
    Profile p({
      required String id,
      required UserRole role,
      required String name,
      required String email,
      String? mobile,
      String? idNo,
      PersonType type = PersonType.student,
      Department? dep,
      String? office,
      String? designation,
      Organizer? org,
      bool original = false,
    }) {
      final staff = role.isStaff;
      return Profile(
        id: id,
        role: role,
        personType: staff ? type : null,
        fullName: name,
        email: email,
        mobile: staff ? mobile : null,
        idNumber: staff ? idNo : null,
        departmentId: staff ? dep?.id : null,
        departmentName: staff ? dep?.name : null,
        officeOrDepartment: staff ? office : null,
        designation: staff ? designation : null,
        isOriginalSuperAdmin: original,
        createdAt: now.subtract(const Duration(days: 40)),
        organizerId: org?.id,
        organizerName: org?.name,
        organizerType: org?.type,
        termsAccepted: '1.0',
        privacyAccepted: '1.0',
      );
    }

    void add(Profile profile) => accounts[profile.email] = DemoAccount(profile, demoPassword);

    add(p(
      id: 'u-student',
      role: UserRole.user,
      name: 'Ayesha Rahman',
      email: 'demo.student@diu.edu.bd',
    ));
    add(p(
      id: 'u-student2',
      role: UserRole.user,
      name: 'Rafi Ahmed',
      email: 'demo.student2@s.diu.edu.bd',
    ));
    add(p(
      id: 'u-employee',
      role: UserRole.user,
      name: 'Nasrin Sultana',
      email: 'demo.employee@daffodilvarsity.edu.bd',
    ));
    add(p(
      id: 'u-admin',
      role: UserRole.admin,
      name: 'Tanvir Hasan',
      email: 'demo.admin@diu.edu.bd',
      mobile: '01700000004',
      idNo: '241-15-004',
      dep: cse,
      org: cpc,
    ));
    add(p(
      id: 'u-admin2',
      role: UserRole.admin,
      name: 'Sadia Islam',
      email: 'demo.admin2@diu.edu.bd',
      mobile: '01700000005',
      idNo: '241-15-005',
      dep: cse,
      org: cpc,
    ));
    add(p(
      id: 'u-super',
      role: UserRole.superAdmin,
      name: 'Nusrat Jahan',
      email: 'demo.super@diu.edu.bd',
      mobile: '01700000006',
      idNo: '231-15-006',
      dep: cse,
      original: true,
    ));
    add(p(
      id: 'u-super2',
      role: UserRole.superAdmin,
      name: 'Mahmudul Karim',
      email: 'demo.super2@diu.edu.bd',
      mobile: '01700000007',
      idNo: 'EMP-2002',
      type: PersonType.employee,
      office: 'Students\' Affairs',
      designation: 'Coordinator',
    ));
  }

  int activeEventCount(String organizerId) => events.values
      .where((e) =>
          e.organizerId == organizerId &&
          (e.status == EventStatus.published || e.status == EventStatus.postponed) &&
          !e.hasEnded)
      .length;

  /// App settings limits (CR-01.1.3, CR-08.1); tests may change them.
  AppLimits limits = AppLimits.defaults;

  /// CR-05.5 – the other app_config values of the demo.
  final config = <String, Object?>{
    'max_lead_days': 60,
    'max_photos': 5,
    'max_photo_mb': 15,
    'storage_quota_mb': 1024,
    'email_daily_budget': 200,
    'support_reply_text': 'We reply within 48 hours.',
    'min_app_version': '1.0.0',
    'latest_app_version': '1.1.0',
    'latest_app_notes': '',
    'apk_url': '',
    'apk_sha256': '',
    'terms_version': '1.1',
    'privacy_version': '1.1',
    'play_store_url': '',
  };

  ReferenceData get reference => ReferenceData(
        departments: List.unmodifiable(departments),
        organizers: List.unmodifiable(organizers),
        categories: List.unmodifiable(categories),
      );

  /// The event as the signed-in person sees it: only their own mark. No
  /// role ever gets the number of interested people (1.1 decision).
  EventItem eventFor(String id) {
    final e = events[id]!;
    final me = currentProfile;
    final marks = interests[id] ?? const <String, DateTime>{};
    return e.copyWith(isInterested: me != null && marks.containsKey(me.id));
  }

  /// People who marked an event (who hears about its changes, CR-17.1.1).
  Set<String> interestedIn(String id) => {...?interests[id]?.keys};

  Profile? profileById(String id) {
    for (final a in accounts.values) {
      if (a.profile.id == id) return a.profile;
    }
    return null;
  }

  void _seedEvents() {
    DateTime at(int days, int hour, [int minute = 0]) {
      final w = DhakaTime.wall(DateTime.now().toUtc()).add(Duration(days: days));
      return DhakaTime.fromWall(w.year, w.month, w.day, hour, minute);
    }

    var n = 0;
    void add({
      required String title,
      required String organizer,
      required String category,
      required DateTime start,
      DateTime? end,
      required String venue,
      required String description,
      String? banner,
      EventStatus status = EventStatus.published,
      String? note,
      String? video,
      String? registration,
      List<String> interestedIds = const [],
      DateTime? regOpens,
      DateTime? regCloses,
      CardDateMode cardMode = CardDateMode.event,
      String? cardText,
    }) {
      final id = 'ev-${n++}';
      final o = organizerNamed(organizer);
      final c = categoryNamed(category);
      final photos = banner == null
          ? <EventPhoto>[]
          : [
              EventPhoto(
                id: '$id-p0',
                eventId: id,
                fullPath: 'asset:assets/demo/$banner.jpg',
                thumbPath: 'asset:assets/demo/$banner.jpg',
                width: 1200,
                height: 675,
              ),
            ];
      final now = DateTime.now().toUtc();
      events[id] = EventItem(
        id: id,
        organizerId: o.id,
        organizerName: o.name,
        organizerType: o.type,
        categoryId: c.id,
        categoryName: c.name,
        title: title,
        venue: venue,
        descriptionMd: description,
        startsAt: start,
        endsAt: end,
        status: status,
        statusNote: note,
        videoUrl: video,
        registrationUrl: registration,
        publishedAt: status == EventStatus.draft ? null : now.subtract(Duration(hours: 3 * n)),
        createdAt: now.subtract(Duration(days: 2, hours: n)),
        updatedAt: now.subtract(Duration(hours: n)),
        thumbPath: photos.isEmpty ? null : photos.first.thumbPath,
        photos: photos,
        photoCount: photos.length,
        descriptionText: description,
        registrationOpensAt: regOpens,
        registrationClosesAt: regCloses,
        cardDateMode: cardMode,
        cardDateText: cardText,
        videoPlatform: video == null ? null : 'YouTube',
        videoKind: video == null ? null : 'video',
        videoPlayable: video != null,
      );
      interests[id] = {for (final g in interestedIds) g: now.subtract(Duration(hours: 5 + n))};
    }

    const fans = ['u-student', 'u-student2', 'u-employee', 'u-admin2'];
    add(
      title: 'CPC Intra-University Hackathon 2026',
      organizer: 'Computer and Programming Club',
      category: 'Competition',
      start: at(2, 10),
      end: at(2, 18),
      venue: 'Knowledge Tower, Room 1001',
      banner: 'hackathon',
      registration: 'https://forms.gle/demo-hackathon',
      regOpens: at(-5, 10),
      regCloses: at(1, 23, 59),
      cardMode: CardDateMode.registrationDeadline,
      video: 'https://youtu.be/dQw4w9WgXcQ',
      interestedIds: fans,
      description: '**Build something amazing in 8 hours!** Teams of 2–4 solve real campus problems '
          'with mentors from the industry.\n\n## What you get\n- ==Prizes worth 50,000 BDT==\n'
          '- Lunch, snacks and swag\n- Certificates for every finisher\n\n'
          '*Bring your laptop and charger.* Questions? Visit [our page](https://daffodilvarsity.edu.bd).',
    );
    add(
      title: 'AI Seminar: Building with Large Language Models',
      organizer: 'AI Club',
      category: 'Seminar',
      start: at(0, 15),
      end: at(0, 23, 30),
      venue: 'Auditorium 2, Main Campus',
      banner: 'seminar',
      interestedIds: ['u-student', 'u-employee'],
      description: 'An evening talk on how **large language models** work and how students can use them '
          'responsibly in projects.\n\nSpeaker: *Dr. A. Karim*, AI researcher.',
    );
    add(
      title: 'Flutter Workshop: Your First Mobile App',
      organizer: 'Computer and Programming Club',
      category: 'Workshop',
      start: at(1, 14),
      end: at(1, 17),
      venue: 'Lab 4, AB4 Building',
      banner: 'workshop',
      interestedIds: ['u-student2'],
      description: 'Hands-on workshop: install Flutter, build a small app and run it on your phone. '
          '==Seats are limited to 40.==',
    );
    add(
      title: 'DIU Career Fair 2026',
      organizer: 'Career Development Center',
      category: 'Career',
      start: at(5, 9, 30),
      end: at(5, 16),
      venue: 'DIU Central Field',
      banner: 'career',
      registration: 'https://forms.gle/demo-careerfair',
      regOpens: at(1, 10),
      regCloses: at(4, 23, 59),
      interestedIds: ['u-student', 'u-student2', 'u-employee'],
      description: '40+ companies, on-the-spot interviews and CV clinics. **Bring printed CVs.**',
    );
    add(
      title: 'Cultural Night: Songs of Autumn',
      organizer: 'Cultural Club',
      category: 'Music & Performance',
      start: at(8, 18),
      end: at(8, 21, 30),
      venue: 'Open Air Stage',
      banner: 'cultural',
      description: 'Music, dance and drama by DIU students. Families are welcome.',
    );
    add(
      title: 'Inter-Department Football Final',
      organizer: 'Running Community',
      category: 'Sports',
      start: at(3, 15, 30),
      venue: 'DIU Sports Complex',
      banner: 'sports',
      interestedIds: ['u-student'],
      description: 'CSE vs SWE in the final of the inter-department cup. Come and cheer!',
    );
    add(
      title: 'Blood Donation Camp',
      organizer: 'Blood Donors Club',
      category: 'Volunteering & Social Work',
      start: at(4, 10),
      end: at(4, 15),
      venue: 'Medical Center, Ground Floor',
      description: 'Donate blood, save lives. Free health check-up for every donor.',
    );
    add(
      title: 'Research Methodology Webinar',
      organizer: 'Research Society',
      category: 'Webinar',
      start: at(2, 20),
      end: at(2, 21, 30),
      venue: 'Online (Google Meet)',
      description: 'How to choose a topic, read papers and write your first paper. Link will be shared.',
    );
    add(
      title: 'Robotics Bootcamp',
      organizer: 'Robotics Club',
      category: 'Training & Bootcamp',
      start: at(11, 10),
      end: at(13, 17),
      venue: 'Robotics Lab',
      banner: 'workshop',
      regOpens: at(-6, 10),
      regCloses: at(-1, 17),
      description: 'A three-day bootcamp on Arduino, sensors and line-following robots.',
    );
    add(
      title: 'Photography Walk: Campus Colours',
      organizer: 'Photographic Society',
      category: 'Arts & Exhibition',
      start: at(6, 7),
      end: at(6, 10),
      venue: 'Main Gate',
      cardMode: CardDateMode.custom,
      cardText: 'Morning walk · bring any camera',
      description: 'Morning photo walk around the campus. Any camera or phone is fine.',
    );
    add(
      title: 'Orientation Program for New Students',
      organizer: 'Students\' Affairs',
      category: 'Recruitment & Orientation',
      start: at(7, 10),
      end: at(7, 13),
      venue: 'Auditorium 1',
      description: 'Welcome session for the new intake with campus tour and club stalls.',
    );
    add(
      title: 'Model UN Conference',
      organizer: 'Model United Nations Association',
      category: 'Competition',
      start: at(9, 10),
      end: at(10, 17),
      venue: 'Seminar Hall',
      status: EventStatus.postponed,
      note: 'Moved by two days because of the mid-term exam schedule.',
      interestedIds: ['u-student2'],
      description: 'Two-day Model United Nations conference with 8 committees.',
    );
    add(
      title: 'Chess Open 2026',
      organizer: 'Chess Club of DIU',
      category: 'Competition',
      start: at(9, 14),
      venue: 'Student Lounge',
      status: EventStatus.cancelled,
      note: 'Cancelled because the venue is not available. A new date will be announced.',
      interestedIds: ['u-student'],
      description: 'Rapid chess tournament open to all students.',
    );
    add(
      title: 'CPC Code Sprint (draft)',
      organizer: 'Computer and Programming Club',
      category: 'Tech',
      start: at(12, 10),
      venue: 'Lab 1',
      status: EventStatus.draft,
      description: 'Draft: a monthly code sprint. Details to be finalised.',
    );
  }

  /// Short artificial delay so loaders and haptics behave like the real app.
  /// Tests and developer tools: the next N new photos fail to upload
  /// (CR-09.2.4).
  int failPhotoUploads = 0;

  /// Tests: the next video link checks fail as if offline (CR-10.2.5).
  bool failLinkChecks = false;

  Future<void> latency([int ms = 350]) => Future<void>.delayed(Duration(milliseconds: ms));
}

/// A report in demo mode.
class FeedbackRecord {
  FeedbackRecord({required this.id, required this.stars, this.comment, required this.createdAt});

  final String id;
  int stars;
  String? comment;
  bool hidden = false;
  final DateTime createdAt;
}

class ReportRecord {
  ReportRecord({
    required this.id,
    required this.eventId,
    required this.reporterId,
    required this.reason,
    this.details,
    required this.createdAt,
  });

  final String id;
  final String eventId;
  final String reporterId;
  final ReportReason reason;
  final String? details;
  final DateTime createdAt;
  ReportStatus status = ReportStatus.open;
  String? adminResponse;
  DateTime? adminRespondedAt;
}
