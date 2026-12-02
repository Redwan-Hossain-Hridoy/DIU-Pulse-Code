import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/widgets/search_picker.dart';
import '../../data/models/event.dart';
import '../../data/models/reference.dart';
import '../events/widgets/event_widgets.dart';

/// R3.1 / CR-02.1 – organizers in two collapsible groups, "Clubs" and
/// "Institutes", each A–Z. [counts] adds the pulse icon with the number of
/// upcoming events (CR-02.6.4); the type is shown under names in search
/// results (CR-16.2.2).
List<PickerOption<String>> organizerOptions(ReferenceData r, {UpcomingCounts counts = UpcomingCounts.none}) => [
      for (final o in r.clubs)
        PickerOption(
          value: o.id,
          label: o.name,
          group: 'Clubs',
          icon: LucideIcons.usersRound,
          count: counts.organizer(o.id),
          kind: 'Club',
        ),
      for (final o in r.institutes)
        PickerOption(
          value: o.id,
          label: o.name,
          group: 'Institutes',
          icon: LucideIcons.landmark,
          count: counts.organizer(o.id),
          kind: 'Institute',
        ),
    ];

/// Categories A–Z with "Others" last (CR-16.3.3).
List<PickerOption<String>> categoryOptions(ReferenceData r, {UpcomingCounts counts = UpcomingCounts.none}) => [
      for (final c in r.categoriesAz)
        PickerOption(value: c.id, label: c.name, icon: categoryIcon(c.name), count: counts.category(c.id)),
    ];
