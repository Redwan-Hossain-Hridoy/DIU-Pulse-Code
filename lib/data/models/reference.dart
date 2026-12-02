import 'profile.dart';

class Department {
  const Department({required this.id, required this.name, this.sortOrder = 0});

  final String id;
  final String name;
  final int sortOrder;

  factory Department.fromJson(Map<String, dynamic> j) => Department(
        id: j['id'] as String,
        name: j['name'] as String,
        sortOrder: (j['sort_order'] ?? 0) as int,
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'sort_order': sortOrder};
}

class Organizer {
  const Organizer({
    required this.id,
    required this.name,
    required this.type,
    this.isActive = true,
    this.adminCount = 0,
    this.activeEventCount = 0,
    this.logoPath,
  });

  final String id;
  final String name;
  final OrganizerType type;
  final bool isActive;

  /// CR-03.5 – logo in storage (null: default card with initials).
  final String? logoPath;
  final int adminCount;
  final int activeEventCount;

  factory Organizer.fromJson(Map<String, dynamic> j) => Organizer(
        id: j['id'] as String,
        name: j['name'] as String,
        type: OrganizerType.parse(j['type'] as String?),
        isActive: (j['is_active'] ?? true) as bool,
        adminCount: ((j['admin_count'] ?? 0) as num).toInt(),
        activeEventCount: ((j['active_event_count'] ?? 0) as num).toInt(),
        logoPath: j['logo_path'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type.db,
        'is_active': isActive,
        'admin_count': adminCount,
        'active_event_count': activeEventCount,
        'logo_path': logoPath,
      };
}

class Category {
  const Category({required this.id, required this.name, this.isSystem = false, this.sortOrder = 100});

  final String id;
  final String name;
  final bool isSystem;
  final int sortOrder;

  factory Category.fromJson(Map<String, dynamic> j) => Category(
        id: j['id'] as String,
        name: j['name'] as String,
        isSystem: (j['is_system'] ?? false) as bool,
        sortOrder: (j['sort_order'] ?? 100) as int,
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'is_system': isSystem, 'sort_order': sortOrder};
}

/// Limits a Super Admin may lower in App settings (table app_config,
/// CR-01.1.3, CR-08.1). The database checks the same values.
class AppLimits {
  const AppLimits({
    this.maxLeadDays = 60,
    this.maxPhotos = 5,
    this.maxPhotoMb = 15,
    this.supportReplyText = 'We reply within 48 hours.',
  });

  final int maxLeadDays;
  final int maxPhotos;
  final int maxPhotoMb;

  /// CR-06.2.4 – setting support_reply_text.
  final String supportReplyText;

  int get maxPhotoBytes => maxPhotoMb * 1024 * 1024;
  Duration get maxLead => Duration(days: maxLeadDays);

  static const defaults = AppLimits();

  /// Rows of app_config (key, value). Values out of range use the default.
  factory AppLimits.fromConfig(Map<String, dynamic> m) {
    int read(String key, int def, int min, int max) {
      final v = int.tryParse('${m[key] ?? ''}'.replaceAll('"', ''));
      return v == null || v < min || v > max ? def : v;
    }

    return AppLimits(
      maxLeadDays: read('max_lead_days', 60, 14, 60),
      maxPhotos: read('max_photos', 5, 1, 5),
      maxPhotoMb: read('max_photo_mb', 15, 5, 20),
      supportReplyText: switch (m['support_reply_text']) {
        final String t when t.trim().isNotEmpty => t.trim(),
        _ => 'We reply within 48 hours.',
      },
    );
  }
}

/// All three reference lists, loaded together.
class ReferenceData {
  const ReferenceData({
    required this.departments,
    required this.organizers,
    required this.categories,
  });

  final List<Department> departments;
  final List<Organizer> organizers;
  final List<Category> categories;

  static const empty = ReferenceData(departments: [], organizers: [], categories: []);

  /// CR-16.3: every list A–Z by name, ignoring upper/lower case.
  static int byName(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());

  List<Department> get departmentsAz => [...departments]..sort((a, b) => byName(a.name, b.name));

  /// A–Z with the system category "Others" last (CR-16.3.1).
  List<Category> get categoriesAz => [...categories]
    ..sort((a, b) {
      if (a.isSystem != b.isSystem) return a.isSystem ? 1 : -1;
      return byName(a.name, b.name);
    });

  List<Organizer> get clubs =>
      organizers.where((o) => o.type == OrganizerType.club).toList()..sort((a, b) => byName(a.name, b.name));

  List<Organizer> get institutes =>
      organizers.where((o) => o.type == OrganizerType.institute).toList()..sort((a, b) => byName(a.name, b.name));

  Organizer? organizer(String? id) {
    for (final o in organizers) {
      if (o.id == id) return o;
    }
    return null;
  }

  Category? category(String? id) {
    for (final c in categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  Department? department(String? id) {
    for (final d in departments) {
      if (d.id == id) return d;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
        'departments': departments.map((e) => e.toJson()).toList(),
        'organizers': organizers.map((e) => e.toJson()).toList(),
        'categories': categories.map((e) => e.toJson()).toList(),
      };

  factory ReferenceData.fromJson(Map<String, dynamic> j) => ReferenceData(
        departments: [
          for (final e in (j['departments'] as List? ?? [])) Department.fromJson(Map<String, dynamic>.from(e as Map)),
        ],
        organizers: [
          for (final e in (j['organizers'] as List? ?? [])) Organizer.fromJson(Map<String, dynamic>.from(e as Map)),
        ],
        categories: [
          for (final e in (j['categories'] as List? ?? [])) Category.fromJson(Map<String, dynamic>.from(e as Map)),
        ],
      );
}
