/// R1.1 – three roles.
enum UserRole {
  user('user', 'User'),
  admin('admin', 'Admin'),
  superAdmin('super_admin', 'Super Admin');

  const UserRole(this.db, this.label);
  final String db;
  final String label;

  static UserRole parse(String? v) =>
      UserRole.values.firstWhere((r) => r.db == v, orElse: () => UserRole.user);

  bool get isStaff => this != UserRole.user;
}

/// R2.4 – Student or Employee.
enum PersonType {
  student('student', 'Student'),
  employee('employee', 'Employee');

  const PersonType(this.db, this.label);
  final String db;
  final String label;

  static PersonType parse(String? v) =>
      PersonType.values.firstWhere((t) => t.db == v, orElse: () => PersonType.student);

  /// Users have no type since v1.1 (CR-12): null stays null.
  static PersonType? tryParse(String? v) {
    for (final t in PersonType.values) {
      if (t.db == v) return t;
    }
    return null;
  }
}

enum OrganizerType {
  club('club', 'Club'),
  institute('institute', 'Institute');

  const OrganizerType(this.db, this.label);
  final String db;
  final String label;

  static OrganizerType parse(String? v) =>
      OrganizerType.values.firstWhere((t) => t.db == v, orElse: () => OrganizerType.club);
}

/// The signed-in person (result of the `my_profile()` database function).
/// Since v1.1 a User has only a name and an email (CR-12); type, ID,
/// department or office, designation and mobile belong to staff accounts.
class Profile {
  const Profile({
    required this.id,
    required this.role,
    this.personType,
    required this.fullName,
    required this.email,
    this.mobile,
    this.idNumber,
    this.departmentId,
    this.departmentName,
    this.officeOrDepartment,
    this.designation,
    this.suspended = false,
    this.isOriginalSuperAdmin = false,
    this.createdAt,
    this.organizerId,
    this.organizerName,
    this.organizerType,
    this.termsAccepted,
    this.privacyAccepted,
    this.termsVersion = '1.0',
    this.privacyVersion = '1.0',
  });

  final String id;
  final UserRole role;
  final PersonType? personType;
  final String fullName;
  final String email;
  final String? mobile;
  final String? idNumber;
  final String? departmentId;
  final String? departmentName;
  final String? officeOrDepartment;
  final String? designation;
  final bool suspended;
  final bool isOriginalSuperAdmin;
  final DateTime? createdAt;
  final String? organizerId;
  final String? organizerName;
  final OrganizerType? organizerType;
  final String? termsAccepted;
  final String? privacyAccepted;
  final String termsVersion;
  final String privacyVersion;

  /// Department for students, typed office for employees (staff only).
  String get departmentOrOffice =>
      (personType == PersonType.student ? departmentName : officeOrDepartment) ??
      departmentName ??
      officeOrDepartment ??
      '—';

  String get idLabel => personType == PersonType.employee ? 'Employee ID' : 'Student ID';

  bool get isStaff => role.isStaff;


  /// Spec 4.4 step 5 – a newer Terms/Privacy version must be accepted first.
  bool get needsTerms => termsAccepted != termsVersion || privacyAccepted != privacyVersion;

  bool get isAdmin => role == UserRole.admin;
  bool get isSuperAdmin => role == UserRole.superAdmin;

  String get firstName {
    final parts = fullName.trim().split(RegExp(r'\s+'));
    if (parts.length > 1 && parts.first.toLowerCase().replaceAll('.', '') == 'md') {
      return parts[1];
    }
    return parts.first;
  }

  factory Profile.fromJson(Map<String, dynamic> j) => Profile(
        id: j['id'] as String,
        role: UserRole.parse(j['role'] as String?),
        personType: PersonType.tryParse(j['person_type'] as String?),
        fullName: (j['full_name'] ?? '') as String,
        email: (j['email'] ?? '') as String,
        mobile: j['mobile'] as String?,
        idNumber: j['id_number'] as String?,
        departmentId: j['department_id'] as String?,
        departmentName: j['department_name'] as String?,
        officeOrDepartment: j['office_or_department'] as String?,
        designation: j['designation'] as String?,
        suspended: j['status'] == 'suspended',
        isOriginalSuperAdmin: (j['is_original_super_admin'] ?? false) as bool,
        createdAt: j['created_at'] == null ? null : DateTime.parse(j['created_at'] as String),
        organizerId: j['organizer_id'] as String?,
        organizerName: j['organizer_name'] as String?,
        organizerType:
            j['organizer_type'] == null ? null : OrganizerType.parse(j['organizer_type'] as String?),
        termsAccepted: j['terms_accepted'] as String?,
        privacyAccepted: j['privacy_accepted'] as String?,
        termsVersion: (j['terms_version'] ?? '1.0') as String,
        privacyVersion: (j['privacy_version'] ?? '1.0') as String,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role.db,
        'person_type': personType?.db,
        'full_name': fullName,
        'email': email,
        'mobile': mobile,
        'id_number': idNumber,
        'department_id': departmentId,
        'department_name': departmentName,
        'office_or_department': officeOrDepartment,
        'designation': designation,
        'status': suspended ? 'suspended' : 'active',
        'is_original_super_admin': isOriginalSuperAdmin,
        'created_at': createdAt?.toIso8601String(),
        'organizer_id': organizerId,
        'organizer_name': organizerName,
        'organizer_type': organizerType?.db,
        'terms_accepted': termsAccepted,
        'privacy_accepted': privacyAccepted,
        'terms_version': termsVersion,
        'privacy_version': privacyVersion,
      };

  Profile copyWith({
    String? fullName,
    String? mobile,
    String? termsAccepted,
    String? privacyAccepted,
    UserRole? role,
    bool? isOriginalSuperAdmin,
  }) =>
      Profile.fromJson({
        ...toJson(),
        'full_name': fullName ?? this.fullName,
        'mobile': mobile ?? this.mobile,
        'terms_accepted': termsAccepted ?? this.termsAccepted,
        'privacy_accepted': privacyAccepted ?? this.privacyAccepted,
        'role': (role ?? this.role).db,
        'is_original_super_admin': isOriginalSuperAdmin ?? this.isOriginalSuperAdmin,
      });
}

/// Fields collected on the "Create account" step (CR-12.1.1: the name;
/// the password is passed separately and set through Supabase Auth).
class RegistrationInput {
  const RegistrationInput({required this.fullName});

  final String fullName;
}
