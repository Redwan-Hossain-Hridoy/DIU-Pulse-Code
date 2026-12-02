import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/demo/demo_auth_repository.dart';
import '../data/demo/demo_event_repository.dart';
import '../data/demo/demo_reference_repository.dart';
import '../data/demo/demo_store.dart';
import '../data/models/reference.dart';
import '../data/repositories/auth_repository.dart';
import '../data/repositories/event_repository.dart';
import '../data/repositories/reference_repository.dart';
import '../data/supabase/supabase_auth_repository.dart';
import '../data/supabase/supabase_event_repository.dart';
import '../data/supabase/supabase_reference_repository.dart';
import 'app_state.dart';

/// Spec 15.2 – the one place that chooses demo or Supabase implementations.
bool _live(Ref ref) => ref.watch(dataModeProvider) == DataMode.live;

final supabaseProvider = Provider<SupabaseClient>((ref) => Supabase.instance.client);

final demoStoreProvider = Provider<DemoStore>((ref) => DemoStore());

final authRepositoryProvider = Provider<AuthRepository>((ref) => _live(ref)
    ? SupabaseAuthRepository(ref.watch(supabaseProvider))
    : DemoAuthRepository(ref.watch(demoStoreProvider)));

final referenceRepositoryProvider = Provider<ReferenceRepository>((ref) => _live(ref)
    ? SupabaseReferenceRepository(ref.watch(supabaseProvider))
    : DemoReferenceRepository(ref.watch(demoStoreProvider)));

/// Departments, organizers and categories. Refresh with `ref.invalidate`.
final referenceDataProvider = FutureProvider<ReferenceData>((ref) async {
  return ref.watch(referenceRepositoryProvider).load();
});

/// CR-01.1.3 / CR-08.1 – limits from App settings.
final appLimitsProvider = FutureProvider<AppLimits>((ref) async {
  return ref.watch(referenceRepositoryProvider).limits();
});

final eventRepositoryProvider = Provider<EventRepository>((ref) => _live(ref)
    ? SupabaseEventRepository(ref.watch(supabaseProvider))
    : DemoEventRepository(ref.watch(demoStoreProvider)));
