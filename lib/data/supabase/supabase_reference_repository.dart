import '../../core/services/app_update.dart';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/app_constants.dart';
import '../../core/services/photo_processor.dart';
import '../models/organizer_page.dart';

import '../models/profile.dart';
import '../models/reference.dart';
import '../repositories/reference_repository.dart';
import 'guard.dart';

class SupabaseReferenceRepository implements ReferenceRepository {
  SupabaseReferenceRepository(this._db);

  final SupabaseClient _db;

  @override
  Future<ReferenceData> load() => guardRead(() async {
        final results = await Future.wait([
          // CR-16.3.2: ordered by name here and again on the phone.
          _db.from('departments').select('id, name, sort_order').order('name'),
          _db.from('organizers').select('id, name, type, is_active, logo_path').order('name'),
          _db.from('categories').select('id, name, is_system, sort_order').order('is_system').order('name'),
        ]);
        return ReferenceData(
          departments: [for (final r in results[0]) Department.fromJson(r)],
          organizers: [for (final r in results[1]) Organizer.fromJson(r)],
          categories: [for (final r in results[2]) Category.fromJson(r)],
        );
      });

  @override
  Future<AppLimits> limits() async {
    try {
      final rows = await _db
          .from('app_config')
          .select('key, value')
          .inFilter('key', ['max_lead_days', 'max_photos', 'max_photo_mb', 'support_reply_text'])
          .timeout(const Duration(seconds: 6));
      return AppLimits.fromConfig({for (final r in rows) r['key'] as String: r['value']});
    } catch (_) {
      return AppLimits.defaults;
    }
  }

  @override
  Future<UpdateConfig?> updateConfig() async {
    try {
      final rows = await _db
          .from('app_config')
          .select('key, value')
          .inFilter('key', UpdateConfig.keys)
          .timeout(const Duration(seconds: 6));
      return UpdateConfig.fromConfig({for (final r in rows) r['key'] as String: r['value']});
    } catch (_) {
      return null;
    }
  }

  StorageFileApi get _bucket => _db.storage.from(AppRules.photoBucket);

  @override
  String logoUrl(String path) => _bucket.getPublicUrl(path);

  @override
  Future<OrganizerPage> organizerPage(String organizerId) => guardRead(() async {
        final results = await Future.wait([
          _db.from('organizers').select('id, name, type, description, logo_path').eq('id', organizerId).single(),
          _db.from('organizer_links').select('label, url').eq('organizer_id', organizerId).order('sort_order'),
          _db
              .from('organizer_contacts')
              .select('name, position, department, mobile, email')
              .eq('organizer_id', organizerId)
              .order('sort_order'),
        ]);
        final o = Map<String, dynamic>.from(results[0] as Map);
        return OrganizerPage(
          id: o['id'] as String,
          name: o['name'] as String,
          type: OrganizerType.parse(o['type'] as String?),
          description: (o['description'] ?? '') as String,
          logoPath: o['logo_path'] as String?,
          links: [for (final r in results[1] as List) OrganizerLink.fromJson(Map<String, dynamic>.from(r as Map))],
          contacts: [
            for (final r in results[2] as List) OrganizerContact.fromJson(Map<String, dynamic>.from(r as Map)),
          ],
        );
      });

  @override
  Future<void> saveOrganizerProfile(String organizerId, OrganizerProfileInput input) => guard(() async {
        String? uploaded;
        String? logo;
        if (input.newLogoPath != null) {
          final bytes = await PhotoProcessor.processLogo(await File(input.newLogoPath!).readAsBytes());
          uploaded = '$organizerId/logo/${const Uuid().v4()}.webp';
          await _bucket.uploadBinary(uploaded, bytes,
              fileOptions: const FileOptions(contentType: 'image/webp', cacheControl: '604800', upsert: false));
          logo = uploaded;
        } else if (!input.removeLogo) {
          final row = await _db.from('organizers').select('logo_path').eq('id', organizerId).single();
          logo = row['logo_path'] as String?;
        }
        try {
          final old = await _db.rpc('save_organizer_profile', params: {
            'p_organizer_id': organizerId,
            'p_description': input.description.trim(),
            'p_logo_path': logo,
            'p_links': [for (final l in input.links) l.toJson()],
            'p_contacts': [
              for (var i = 0; i < input.contacts.length; i++)
                {...input.contacts[i].toJson(), 'consent': i < input.consented.length && input.consented[i]},
            ],
          });
          // CR-03.5.4.3: replacing the logo deletes the old file.
          if (old is String && old.isNotEmpty) await _bucket.remove([old]).catchError((_) => <FileObject>[]);
        } catch (_) {
          if (uploaded != null) await _bucket.remove([uploaded]).catchError((_) => <FileObject>[]);
          rethrow;
        }
      });

  @override
  Future<void> renameOrganizer(String organizerId, String name, OrganizerType type) => guard(() async {
        await _db.from('organizers').update({'name': name.trim(), 'type': type.db}).eq('id', organizerId);
      });

  @override
  Future<List<Organizer>> organizerSummaries() => guardRead(() async {
        final rows = await _db.rpc('organizer_summaries') as List;
        return [for (final r in rows) Organizer.fromJson(Map<String, dynamic>.from(r as Map))];
      });

  @override
  Future<void> addOrganizer(String name, OrganizerType type) => guard(() async {
        await _db.from('organizers').insert({'name': name.trim(), 'type': type.db});
      });

  @override
  Future<void> addCategory(String name) => guard(() async {
        await _db.from('categories').insert({'name': name.trim()});
      });

  @override
  Future<int> categoryActiveEvents(String categoryId) => guard(() async {
        final n = await _db.rpc('category_active_events', params: {'p_category_id': categoryId});
        return (n as num?)?.toInt() ?? 0;
      });

  @override
  Future<void> deleteCategory(String categoryId) => guard(() async {
        await _db.rpc('delete_category', params: {'p_category_id': categoryId});
      });
}
