import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/haptics.dart';
import '../../core/utils/validators.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/ds.dart';
import '../../core/widgets/gradient_scaffold.dart';
import '../../core/widgets/search_picker.dart';
import '../../data/models/admin.dart';
import '../../data/models/profile.dart';
import '../../data/models/reference.dart';
import '../../state/admin_state.dart';
import '../../state/providers.dart';
import '../../state/session.dart';
import '../common/pickers.dart';

/// Create a new Admin / Super Admin account with a password (form B2.9),
/// promote an existing account ([promote], CR-12.3.1 / CR-22.2.3) or edit
/// the details of a staff account (R2.11: Super Admins correct staff
/// details; the email stays locked).
///
/// CR-12.2.3: the type is chosen first from a dropdown; the type-specific
/// fields appear only after the choice, and changing the type clears the
/// other type's fields after a confirmation.
class StaffFormScreen extends ConsumerStatefulWidget {
  const StaffFormScreen({
    super.key,
    required this.role,
    this.organizer,
    this.existing,
    this.promote,
  });

  /// The role the account has or will get.
  final UserRole role;
  final Organizer? organizer;
  final StaffMember? existing;

  /// An existing account found by email that becomes [role].
  final UserLookup? promote;

  @override
  ConsumerState<StaffFormScreen> createState() => _StaffFormScreenState();
}

class _StaffFormScreenState extends ConsumerState<StaffFormScreen> {
  final _form = GlobalKey<FormState>();
  late PersonType? _type = widget.existing?.personType ?? widget.promote?.personType;
  late final _name = TextEditingController(text: widget.existing?.fullName ?? widget.promote?.fullName);
  late final _email = TextEditingController(text: widget.existing?.email ?? widget.promote?.email);
  late final _id = TextEditingController(text: widget.existing?.idNumber ?? widget.promote?.idNumber);
  late final _mobile = TextEditingController(text: widget.existing?.mobile ?? widget.promote?.mobile);
  late final _office = TextEditingController(text: widget.existing?.office ?? widget.promote?.office);
  late final _designation = TextEditingController(text: widget.existing?.designation ?? widget.promote?.designation);
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  late String? _departmentId = widget.existing?.departmentId ?? widget.promote?.departmentId;
  late String? _organizerId = widget.existing?.organizerId ?? widget.organizer?.id;
  bool _busy = false;
  bool _tried = false;
  int _typeField = 0; // rebuilds the dropdown when a type change is cancelled

  bool get _editing => widget.existing != null;
  bool get _promoting => widget.promote != null;
  bool get _creating => !_editing && !_promoting;
  bool get _student => _type == PersonType.student;
  bool get _forAdmin => widget.role == UserRole.admin;

  @override
  void dispose() {
    for (final c in [_name, _email, _id, _mobile, _office, _designation, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  /// CR-12.2.3 – switching type clears the other type's fields (after a
  /// confirmation when something was typed).
  Future<void> _changeType(PersonType? next) async {
    if (next == null || next == _type) return;
    final old = _type;
    final typed = old == PersonType.student
        ? (_departmentId != null || _id.text.trim().isNotEmpty)
        : (old == PersonType.employee &&
            (_office.text.trim().isNotEmpty || _designation.text.trim().isNotEmpty || _id.text.trim().isNotEmpty));
    if (typed) {
      final ok = await confirmDialog(
        context,
        title: 'Change the type to ${next.label}?',
        message: old == PersonType.student
            ? 'The Student ID and department will be cleared.'
            : 'The Employee ID, office or department and designation will be cleared.',
        confirmLabel: 'Change',
      );
      if (!mounted) return;
      if (!ok) {
        setState(() => _typeField++);
        return;
      }
    }
    Haptics.tap();
    setState(() {
      _type = next;
      _id.clear();
      if (next == PersonType.employee) {
        _departmentId = null;
      } else {
        _office.clear();
        _designation.clear();
      }
    });
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() => _tried = true);
    final type = _type;
    if (type == null || !_form.currentState!.validate() || (_student && _departmentId == null)) {
      Haptics.error();
      showSnack(context, 'Please correct the highlighted fields.', error: true);
      return;
    }
    final input = StaffInput(
      personType: type,
      fullName: _name.text,
      email: _email.text,
      mobile: _mobile.text,
      idNumber: _id.text,
      departmentId: _departmentId,
      office: _office.text,
      designation: _designation.text,
    );
    setState(() => _busy = true);
    final repo = ref.read(adminRepositoryProvider);
    try {
      if (_editing) {
        await repo.updateStaff(widget.existing!.id, input,
            organizerId: widget.existing!.role == UserRole.admin ? _organizerId : null);
        // Editing yourself (Super Admin) → reload the profile shown in Settings.
        if (widget.existing!.id == ref.read(currentProfileProvider)?.id) {
          await ref.read(sessionProvider.notifier).refreshProfile();
        }
      } else if (_promoting) {
        _forAdmin
            ? await repo.promoteToAdmin(widget.promote!.email, organizerId: _organizerId!, details: input)
            : await repo.promoteToSuperAdmin(widget.promote!.email, details: input);
      } else if (_forAdmin) {
        await repo.createAdmin(input, organizerId: _organizerId!, password: _password.text);
      } else {
        await repo.createSuperAdmin(input, password: _password.text);
      }
      Haptics.success();
      ref.read(staffVersionProvider.notifier).bump();
      if (!mounted) return;
      showSnack(
        context,
        _editing
            ? 'Details saved.'
            : _promoting
                ? 'Promoted. ${_name.text.trim()} has been notified and signs in through the Admin Portal.'
                : 'Account created. Give ${_name.text.trim()} the email and password — they can sign in now '
                    'through the Admin Portal and will accept the Terms first.',
        success: true,
      );
      Navigator.of(context).pop(true);
    } on AppException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final refData = ref.watch(referenceDataProvider).value;
    final title = _editing
        ? 'Edit details'
        : _promoting
            ? (_forAdmin ? 'Promote to Admin' : 'Promote to Super Admin')
            : (_forAdmin ? 'New Admin' : 'New Super Admin');
    final type = _type;
    return GradientScaffold(
      title: title,
      body: Form(
        key: _form,
        autovalidateMode: _tried ? AutovalidateMode.onUserInteraction : AutovalidateMode.disabled,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
          children: [
            if (widget.organizer != null && !_editing)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: FrostedCard(
                  padding: EdgeInsets.zero,
                  child: ListRowTile(
                    leading: IconTile(icon: LucideIcons.usersRound, tone: context.palette.success),
                    title: widget.organizer!.name,
                    subtitle: 'Organizer this Admin will manage',
                    showChevron: false,
                  ),
                ),
              ),
            if (_editing && widget.existing!.role == UserRole.admin && refData != null) ...[
              SearchPickerField<String>(
                label: 'Organizer',
                allowClear: false,
                value: _organizerId,
                noun: 'organizer',
                options: organizerOptions(refData),
                onChanged: (v) => setState(() => _organizerId = v),
              ),
            ],
            const SizedBox(height: 12),
            _group('Person', [
              // CR-12.2.3 / CR-22.2.2: the type comes first.
              DropdownButtonFormField<PersonType>(
                key: ValueKey('type-$_typeField-${type?.db}'),
                initialValue: type,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: _forAdmin ? 'Admin type' : 'Type',
                  hintText: 'Choose Student or Employee',
                  prefixIcon: Icon(type == PersonType.employee ? LucideIcons.idCard : LucideIcons.graduationCap),
                ),
                items: [
                  for (final t in PersonType.values) DropdownMenuItem(value: t, child: Text(t.label)),
                ],
                validator: (v) => v == null ? 'Choose Student or Employee' : null,
                onChanged: (v) => _changeType(v),
              ),
              if (type != null) ...[
                const SizedBox(height: 14),
                AppTextField(
                  controller: _name,
                  label: 'Full name',
                  hint: 'e.g. Md. Asif Billah',
                  textCapitalization: TextCapitalization.words,
                  validator: Validators.fullName,
                ),
                const SizedBox(height: 12),
                AppTextField(
                  controller: _email,
                  label: 'DIU email',
                  hint: 'name@diu.edu.bd',
                  enabled: _creating,
                  keyboardType: TextInputType.emailAddress,
                  validator: _creating ? Validators.diuEmail : null,
                  info: _creating
                      ? 'One email belongs to one account. If this person already uses DIU Pulse, '
                          'go back and choose "Promote existing User".'
                      : 'The email cannot be changed.',
                ),
                const SizedBox(height: 12),
                AppTextField(
                  controller: _mobile,
                  label: 'Mobile',
                  hint: '01XXXXXXXXX',
                  keyboardType: TextInputType.phone,
                  maxLength: 11,
                  validator: Validators.mobile,
                ),
                const SizedBox(height: 12),
                AppTextField(
                  key: ValueKey('id-${type.db}'),
                  controller: _id,
                  label: _student ? 'Student ID' : 'Employee ID',
                  hint: _student ? 'e.g. 0242310005101086' : 'e.g. EMP-1021',
                  validator: (v) => Validators.idNumber(v, employee: !_student),
                ),
                const SizedBox(height: 12),
                if (_student)
                  SearchPickerField<String>(
                    label: 'Department',
                    hint: 'Choose the department',
                    noun: 'department',
                    allowClear: false,
                    value: _departmentId,
                    errorText: _tried && _departmentId == null ? 'Choose the department' : null,
                    // CR-16.3: A–Z.
                    options: [
                      for (final d in refData?.departmentsAz ?? const <Department>[]) PickerOption(value: d.id, label: d.name),
                    ],
                    onChanged: (v) => setState(() => _departmentId = v),
                  )
                else ...[
                  AppTextField(
                    controller: _office,
                    label: 'Office or department',
                    hint: 'e.g. Registrar Office',
                    textCapitalization: TextCapitalization.words,
                    validator: (v) => Validators.requiredText(v, 'Office or department', max: 120),
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _designation,
                    label: 'Designation',
                    hint: 'e.g. Assistant Director',
                    textCapitalization: TextCapitalization.words,
                    validator: (v) => Validators.requiredText(v, 'Designation', max: 80),
                  ),
                ],
              ],
            ]),
            if (type != null && _creating)
              _group('Sign-in', [
                  AppTextField(
                    controller: _password,
                    label: 'Password',
                    hint: '8+ characters with letters and digits (symbols allowed)',
                    obscure: true,
                    validator: Validators.password,
                    info: 'Share it with the person privately. They can change it later in Settings → Change password.',
                  ),
                  const SizedBox(height: 12),
                  AppTextField(
                    controller: _confirm,
                    label: 'Confirm password',
                    hint: 'Type it again',
                    obscure: true,
                    validator: (v) => Validators.confirmPassword(v, _password.text),
                  ),
              ]),
            if (type != null) ...[
              const SizedBox(height: 8),
              BusyButton(
                label: _editing ? 'Save details' : (_promoting ? 'Promote' : 'Create account'),
                icon: _editing ? LucideIcons.check : (_promoting ? LucideIcons.circleArrowUp : LucideIcons.userPlus),
                busy: _busy,
                onPressed: _save,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Guide v2, section 12 – a frosted card with an overline.
  Widget _group(String overline, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: FrostedCard(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [Overline(overline, padding: const EdgeInsets.only(bottom: 12)), ...children],
          ),
        ),
      );
}
