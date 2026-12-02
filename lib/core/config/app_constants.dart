/// Business rules shared by the app. The database enforces the same rules
/// (constraints, triggers, RPC checks) so they cannot be bypassed; the app
/// checks them first only to give instant feedback.
class AppRules {
  AppRules._();

  /// R2.1 – the four official DIU domains (also in table allowed_email_domains).
  static const List<String> allowedEmailDomains = [
    'diu.edu.bd',
    's.diu.edu.bd',
    'daffodilvarsity.edu.bd',
    'hrdi.ac',
  ];

  // ── Accounts ──────────────────────────────────────────────────────────
  static const int passwordMinLength = 8;
  static const int otpLength = 6;
  static const int otpMaxAttempts = 5;
  static const int otpResendSeconds = 60;
  static const int nameMin = 3, nameMax = 80;
  /// CR-12.1.1 – a User's own name.
  static const int userNameMin = 3, userNameMax = 60;

  // ── Events (R4 table) ──────────────────────────────────────────────────
  static const int titleMin = 5, titleMax = 120;
  static const int venueMin = 3, venueMax = 150;
  static const int descriptionMin = 20, descriptionMax = 3000;
  static const Duration minLead = Duration(hours: 1);

  /// CR-01.1.3 – default of the setting max_lead_days (14–60).
  static const int maxLeadDays = 60;
  static const Duration maxDuration = Duration(days: 7);
  static const Duration deleteAfterEnd = Duration(hours: 24);

  /// CR-08.1 – defaults of the settings max_photos and max_photo_mb.
  static const int maxPhotos = 5;
  static const int maxPhotoMb = 15;
  static const int maxPhotoBytes = maxPhotoMb * 1024 * 1024;

  /// CR-01.5.1 – own card date text.
  static const int cardDateMin = 3, cardDateMax = 40;
  static const int statusNoteMax = 300;
  static const int reportDetailsMax = 500;

  // ── Photos (spec 7.2) ──────────────────────────────────────────────────
  static const int fullImageMaxSide = 1920;
  static const int thumbImageMaxSide = 480;
  static const int fullImageQuality = 80;
  static const int thumbImageQuality = 70;
  static const String photoBucket = 'event-photos';

  // ── Lists ──────────────────────────────────────────────────────────────
  static const int feedPageSize = 15;
  static const int inboxPageSize = 30;

  /// Bangladesh has no daylight saving time, so Asia/Dhaka is always UTC+6.
  static const Duration dhakaOffset = Duration(hours: 6);
}
