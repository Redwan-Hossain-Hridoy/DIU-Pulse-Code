import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/demo/demo_admin_repository.dart';
import '../data/models/admin.dart';
import '../data/models/reference.dart';
import '../data/repositories/admin_repository.dart';
import '../data/supabase/supabase_admin_repository.dart';
import 'app_state.dart';
import 'events_state.dart';
import 'providers.dart';

final adminRepositoryProvider = Provider<AdminRepository>((ref) => ref.watch(dataModeProvider) == DataMode.live
    ? SupabaseAdminRepository(ref.watch(supabaseProvider))
    : DemoAdminRepository(ref.watch(demoStoreProvider)));

/// Bumped after every staff / organizer change so lists reload.
final staffVersionProvider = NotifierProvider<StaffVersion, int>(StaffVersion.new);

class StaffVersion extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final myOrganizerAdminsProvider = FutureProvider<List<CoAdmin>>((ref) async {
  ref.watch(staffVersionProvider);
  return ref.watch(adminRepositoryProvider).myOrganizerAdmins();
});

final organizerAdminsProvider = FutureProvider.family<List<StaffMember>, String>((ref, organizerId) async {
  ref.watch(staffVersionProvider);
  return ref.watch(adminRepositoryProvider).organizerAdmins(organizerId);
});

final superAdminsProvider = FutureProvider<List<StaffMember>>((ref) async {
  ref.watch(staffVersionProvider);
  return ref.watch(adminRepositoryProvider).superAdmins();
});

final overviewStatsProvider = FutureProvider<OverviewStats>((ref) async {
  ref.watch(staffVersionProvider);
  ref.watch(eventsVersionProvider);
  return ref.watch(adminRepositoryProvider).overviewStats();
});

/// CR-08.4.4 – Photo storage line on the Overview.
final photoStorageProvider = FutureProvider<StorageUse>((ref) async {
  ref.watch(eventsVersionProvider);
  return ref.watch(adminRepositoryProvider).photoStorage();
});

final organizerSummariesProvider = FutureProvider<List<Organizer>>((ref) async {
  ref.watch(staffVersionProvider);
  ref.watch(eventsVersionProvider);
  return ref.watch(referenceRepositoryProvider).organizerSummaries();
});
