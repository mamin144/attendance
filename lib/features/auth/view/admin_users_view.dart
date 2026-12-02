import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/theme/app_breakpoints.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_type.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/core/utils/validators.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/core/widgets/status_badge.dart';
import 'package:attendance/features/auth/cubit/users_cubit.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';
import 'package:attendance/features/auth/service/auth_service.dart';
import 'package:attendance/l10n/app_localizations.dart';
import 'package:attendance/l10n/l10n_ext.dart';

/// Admin-only team members management.
///
/// Bounded directory (limit 100) with client-side search/filters over the
/// fetched snapshot — no extra reads. Create / edit / activate /
/// deactivate go through [UsersCubit]; Firestore rules enforce
/// authoritatively. Industrial Precision visuals throughout.
class AdminUsersView extends StatelessWidget {
  final UserModel user;
  final UsersCubit? usersCubit;

  const AdminUsersView({super.key, required this.user, this.usersCubit});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) =>
          usersCubit ??
          UsersCubit(authService: AuthService(), currentUser: user),
      child: _AdminUsersBody(currentUser: user),
    );
  }
}

class _AdminUsersBody extends StatelessWidget {
  final UserModel currentUser;

  const _AdminUsersBody({required this.currentUser});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(l.usersTitle)),
      floatingActionButton: currentUser.isAdmin
          ? FloatingActionButton.extended(
              onPressed: () =>
                  openUserForm(context, usersCubit: context.read<UsersCubit>()),
              icon: const Icon(Icons.person_add_alt_rounded),
              label: Text(l.addUser),
            )
          : null,
      body: BlocListener<UsersCubit, UsersState>(
        listener: (context, state) {
          if (state.errorMessage.isNotEmpty) {
            showAppSnack(context, state.errorMessage, kind: AppSnackKind.error);
            context.read<UsersCubit>().clearMessages();
          } else if (state.successMessage.isNotEmpty) {
            showAppSnack(
              context,
              state.successMessage,
              kind: AppSnackKind.success,
            );
            context.read<UsersCubit>().clearMessages();
          }
        },
        child: BlocBuilder<UsersCubit, UsersState>(
          builder: (context, state) {
            if (!currentUser.isAdmin) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.xl),
                  child: Text(l.usersAdminOnly, textAlign: TextAlign.center),
                ),
              );
            }
            if (state.isLoading && state.users.isEmpty) {
              return const Padding(
                padding: EdgeInsets.all(AppSpacing.lg),
                child: SkeletonList(rows: 5),
              );
            }
            return RefreshIndicator(
              onRefresh: () => context.read<UsersCubit>().refreshUsers(),
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.lg,
                  96,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _DirectoryFilters(state: state),
                    const SizedBox(height: AppSpacing.md),
                    if (state.visibleUsers.isEmpty)
                      AppEmptyState(
                        icon: Icons.group_outlined,
                        title: state.users.isEmpty
                            ? l.usersEmptyTitle
                            : l.usersNoMatch,
                        hint: state.users.isEmpty
                            ? l.usersEmptyHint
                            : l.usersNoMatchHint,
                        actionLabel: state.users.isEmpty ? l.addUser : null,
                        onAction: state.users.isEmpty
                            ? () => openUserForm(
                                context,
                                usersCubit: context.read<UsersCubit>(),
                              )
                            : null,
                      )
                    else if (AppBreakpoints.of(context).isExpanded)
                      _UsersTable(
                        users: state.visibleUsers,
                        currentUser: currentUser,
                      )
                    else
                      ...state.visibleUsers.map(
                        (u) => Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: _UserRow(user: u, currentUser: currentUser),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Search + department/role/status filters over the bounded snapshot.
class _DirectoryFilters extends StatelessWidget {
  final UsersState state;

  const _DirectoryFilters({required this.state});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<UsersCubit>();
    final l = AppLocalizations.of(context)!;
    Widget chips<T>({
      required List<T> values,
      required T selected,
      required String Function(T) label,
      required void Function(T) onPick,
    }) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final v in values)
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: FilterChip(
                  label: Text(label(v)),
                  selected: selected == v,
                  onSelected: (_) => onPick(v),
                ),
              ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          decoration: InputDecoration(
            hintText: l.usersSearchHint,
            prefixIcon: const Icon(Icons.search_rounded),
          ),
          textInputAction: TextInputAction.search,
          onChanged: cubit.setQuery,
        ),
        const SizedBox(height: AppSpacing.sm),
        chips<String>(
          values: ['All', ...Departments.all],
          selected: state.departmentFilter,
          label: (v) => v == 'All' ? l.departmentAll : v,
          onPick: cubit.setDepartmentFilter,
        ),
        const SizedBox(height: AppSpacing.sm),
        chips<String>(
          values: ['All', ...UserRole.all],
          selected: state.roleFilter,
          label: (v) => v == 'All' ? l.roleAll : l.roleDisplay(v),
          onPick: cubit.setRoleFilter,
        ),
        const SizedBox(height: AppSpacing.sm),
        chips<String>(
          values: const ['All', 'active', 'inactive'],
          selected: state.statusFilter,
          label: (v) => v == 'All'
              ? l.commonAll
              : (v == 'active' ? l.statusActive : l.statusInactive),
          onPick: cubit.setStatusFilter,
        ),
      ],
    );
  }
}

/// Ledger row — name, employee ID, department, role, status, device.
///
/// Phone + medium. Expanded displays use [_UsersTable] instead.
class _UserRow extends StatelessWidget {
  final UserModel user;
  final UserModel currentUser;

  const _UserRow({required this.user, required this.currentUser});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context)!;
    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        onTap: () => openUserForm(
          context,
          usersCubit: context.read<UsersCubit>(),
          user: user,
          currentUser: currentUser,
        ),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: scheme.outline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(user.name, style: text.titleMedium)),
                  const SizedBox(width: AppSpacing.sm),
                  user.isActive
                      ? StatusBadge.success(l.statusActive)
                      : StatusBadge.neutral(l.statusInactive),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                [
                  if ((user.employeeId ?? '').isNotEmpty)
                    l.usersIdValue(user.employeeId!),
                  user.email,
                ].join('  •  '),
                style: AppType.numeric(
                  text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  StatusBadge.neutral(user.department),
                  StatusBadge.neutral(l.roleDisplay(user.role)),
                  user.hasBoundDevice
                      ? StatusBadge.verified(l.devicesBound)
                      : StatusBadge.neutral(l.devicesUnbound),
                  TextButton.icon(
                    icon: const Icon(Icons.place_outlined, size: 14),
                    label: Text(
                      user.assignedSiteIds.isEmpty
                          ? 'Sites: anywhere'
                          : 'Sites: ${user.assignedSiteIds.length}',
                      style: text.bodySmall,
                    ),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () async {
                      final cubit = context.read<UsersCubit>();
                      List<SiteModel> sites = const [];
                      try {
                        sites = await SiteService().getSites(activeOnly: true);
                      } catch (_) {}
                      if (!context.mounted) return;
                      final picked = await showDialog<List<String>>(
                        context: context,
                        builder: (ctx) {
                          final selected = List<String>.from(
                            user.assignedSiteIds,
                          );
                          return StatefulBuilder(
                            builder: (ctx, setSt) => AlertDialog(
                              title: Text('Assign sites for ${user.name}'),
                              content: SizedBox(
                                width: double.maxFinite,
                                child: sites.isEmpty
                                    ? const Text('No active sites yet.')
                                    : SingleChildScrollView(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            for (final site in sites)
                                              CheckboxListTile(
                                                value: selected.contains(
                                                  site.id,
                                                ),
                                                title: Text(site.name),
                                                onChanged: (v) {
                                                  setSt(() {
                                                    if (v == true) {
                                                      selected.add(site.id);
                                                    } else {
                                                      selected.remove(site.id);
                                                    }
                                                  });
                                                },
                                              ),
                                          ],
                                        ),
                                      ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, null),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(ctx, selected),
                                  child: const Text('Done'),
                                ),
                              ],
                            ),
                          );
                        },
                      );
                      if (picked != null) {
                        await cubit.updateUser(
                          uid: user.uid,
                          assignedSiteIds: picked,
                        );
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dense operational table — expanded displays only.
class _UsersTable extends StatelessWidget {
  final List<UserModel> users;
  final UserModel currentUser;

  const _UsersTable({required this.users, required this.currentUser});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final l = AppLocalizations.of(context)!;
    DataCell mark(Widget child) => DataCell(child);
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columns: [
            DataColumn(label: Text(l.usersName)),
            DataColumn(label: Text(l.usersEmployeeId)),
            DataColumn(label: Text(l.departmentLabel)),
            DataColumn(label: Text(l.roleLabel)),
            DataColumn(label: Text(l.statusLabel)),
            DataColumn(label: Text(l.usersDevice)),
            const DataColumn(label: Text('')),
          ],
          rows: [
            for (final u in users)
              DataRow(
                cells: [
                  mark(
                    Text(
                      u.name,
                      style: text.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  mark(Text(u.employeeId ?? '—')),
                  mark(Text(u.department)),
                  mark(Text(l.roleDisplay(u.role))),
                  mark(
                    u.isActive
                        ? StatusBadge.success(l.statusActive)
                        : StatusBadge.neutral(l.statusInactive),
                  ),
                  mark(
                    u.hasBoundDevice
                        ? StatusBadge.verified(l.devicesBound)
                        : StatusBadge.neutral(l.devicesUnbound),
                  ),
                  mark(
                    IconButton(
                      tooltip: l.usersEditTooltip(u.name),
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => openUserForm(
                        context,
                        usersCubit: context.read<UsersCubit>(),
                        user: u,
                        currentUser: currentUser,
                      ),
                    ),
                  ),
                  mark(
                    IconButton(
                      tooltip: 'Assign sites',
                      icon: const Icon(Icons.place_outlined),
                      onPressed: () async {
                        final cubit = context.read<UsersCubit>();
                        List<SiteModel> sites = const [];
                        try {
                          sites = await SiteService().getSites(
                            activeOnly: true,
                          );
                        } catch (_) {}
                        if (!context.mounted) return;
                        final picked = await showDialog<List<String>>(
                          context: context,
                          builder: (ctx) {
                            final selected = List<String>.from(
                              u.assignedSiteIds,
                            );
                            return StatefulBuilder(
                              builder: (ctx, setSt) => AlertDialog(
                                title: Text('Assign sites for ${u.name}'),
                                content: SizedBox(
                                  width: double.maxFinite,
                                  child: sites.isEmpty
                                      ? const Text('No active sites yet.')
                                      : SingleChildScrollView(
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              for (final site in sites)
                                                CheckboxListTile(
                                                  value: selected.contains(
                                                    site.id,
                                                  ),
                                                  title: Text(site.name),
                                                  onChanged: (v) {
                                                    setSt(() {
                                                      if (v == true) {
                                                        selected.add(site.id);
                                                      } else {
                                                        selected.remove(
                                                          site.id,
                                                        );
                                                      }
                                                    });
                                                  },
                                                ),
                                            ],
                                          ),
                                        ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, null),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(ctx, selected),
                                    child: const Text('Done'),
                                  ),
                                ],
                              ),
                            );
                          },
                        );
                        if (picked != null)
                          await cubit.updateUser(
                            uid: u.uid,
                            assignedSiteIds: picked,
                          );
                      },
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Opens the create/edit user sheet. Shared entry for FAB, row tap and
/// table edit so all paths behave identically.
void openUserForm(
  BuildContext context, {
  required UsersCubit usersCubit,
  UserModel? user,
  UserModel? currentUser,
}) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(sheetContext).viewInsets.bottom,
        left: AppSpacing.xl,
        right: AppSpacing.xl,
        top: AppSpacing.lg,
      ),
      child: _UserFormSheet(
        usersCubit: usersCubit,
        user: user,
        currentUser: currentUser,
      ),
    ),
  );
}

/// Create/edit form, grouped: Personal / Employment / Access.
///
/// Create mode additionally explains the invitation flow (no password
/// field anywhere: the user chooses their own via reset email).
/// Email is immutable (lives in Firebase Auth); binding is managed
/// exclusively on the devices screen, never here.
class _UserFormSheet extends StatefulWidget {
  final UsersCubit usersCubit;
  final UserModel? user;
  final UserModel? currentUser;

  const _UserFormSheet({required this.usersCubit, this.user, this.currentUser});

  @override
  State<_UserFormSheet> createState() => _UserFormSheetState();
}

class _UserFormSheetState extends State<_UserFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _email;
  late final TextEditingController _phone;
  late final TextEditingController _employeeId;
  late final TextEditingController _title;
  late final TextEditingController _department;
  late String _role;
  late String _status;
  bool _saving = false;

  bool get isEdit => widget.user != null;

  bool get isSelf =>
      widget.currentUser != null && widget.user?.uid == widget.currentUser?.uid;

  @override
  void initState() {
    super.initState();
    final u = widget.user;
    _name = TextEditingController(text: u?.name ?? '');
    _email = TextEditingController(text: u?.email ?? '');
    _phone = TextEditingController(text: u?.phoneNumber ?? '');
    _employeeId = TextEditingController(text: u?.employeeId ?? '');
    // Department/title are free-text (approved 2026-11-05): no per-
    // department mapping anymore. Edit keeps the stored value byte for
    // byte; create starts empty and both stay required (the Firestore
    // rules demand non-empty title/department on every write).
    _department = TextEditingController(text: u?.department ?? '');
    _title = TextEditingController(text: u?.title ?? '');
    _role = (u != null && UserRole.all.contains(u.role))
        ? u.role
        : UserRole.employee;
    _status = u?.status ?? UserModel.statusActive;
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _employeeId.dispose();
    _title.dispose();
    _department.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final l = AppLocalizations.of(context)!;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: AppSpacing.xl),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(isEdit ? l.editUser : l.addUser, style: text.titleLarge),
              if (isSelf) ...[
                const SizedBox(height: AppSpacing.sm),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Text(
                    l.usersSelfWarning,
                    style: text.bodySmall?.copyWith(
                      color: scheme.error,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              Text(l.usersPersonal, style: text.labelMedium),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: l.fullName,
                  prefixIcon: const Icon(Icons.person_outline_rounded),
                ),
                validator: Validators.validateName,
              ),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                controller: _email,
                enabled: !isEdit,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: l.emailAddress,
                  prefixIcon: const Icon(Icons.email_outlined),
                ),
                validator: Validators.validateEmail,
              ),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: l.phoneLabel,
                  prefixIcon: const Icon(Icons.phone_outlined),
                ),
                validator: Validators.validatePhoneNumber,
              ),
              const SizedBox(height: AppSpacing.sm),
              TextFormField(
                controller: _employeeId,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: l.employeeIdLabel,
                  prefixIcon: const Icon(Icons.badge_outlined),
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return null;
                  if (v.trim().length < 2) {
                    return l.usersEmployeeIdTooShort;
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(l.employment, style: text.labelMedium),
              const SizedBox(height: AppSpacing.sm),
              // Free-text department/title (approved 2026-11-05): the
              // controlled mapping constrained real org entries (e.g. new
              // departments, CEO), so both are plain inputs. Both are optional
              // (owner decision 2026-12-02); the rules accept them empty.
              TextFormField(
                controller: _department,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: l.departmentLabel,
                  prefixIcon: const Icon(Icons.apartment_outlined),
                ),
                validator: Validators.validateDepartment,
              ),
              const SizedBox(height: AppSpacing.md),
              TextFormField(
                controller: _title,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: l.titleLabel,
                  prefixIcon: const Icon(Icons.work_outline),
                ),
                validator: Validators.validateTitle,
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(l.usersAccess, style: text.labelMedium),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _role,
                      decoration: InputDecoration(labelText: l.roleLabel),
                      items: UserRole.all
                          .map(
                            (r) => DropdownMenuItem(
                              value: r,
                              child: Text(l.roleDisplay(r)),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _role = v);
                      },
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _status,
                      decoration: InputDecoration(labelText: l.statusLabel),
                      items: [
                        DropdownMenuItem(
                          value: UserModel.statusActive,
                          child: Text(l.statusActive),
                        ),
                        DropdownMenuItem(
                          value: UserModel.statusInactive,
                          child: Text(l.statusInactive),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _status = v);
                      },
                    ),
                  ),
                ],
              ),
              if (!isEdit) ...[
                const SizedBox(height: AppSpacing.md),
                Text(
                  l.usersNoPasswordNote,
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(isEdit ? l.saveChanges : l.createUser),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (isSelf &&
        _status == UserModel.statusInactive &&
        widget.user?.status == UserModel.statusActive) {
      final l = AppLocalizations.of(context)!;
      final confirm = await confirmDestructiveAction(
        context: context,
        title: l.usersDeactivateOwnTitle,
        message: l.usersDeactivateOwnMessage,
        confirmLabel: l.usersDeactivate,
      );
      if (!confirm || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      if (isEdit) {
        await widget.usersCubit.updateUser(
          uid: widget.user!.uid,
          name: _name.text,
          phoneNumber: _phone.text,
          title: _title.text.trim(),
          department: _department.text.trim(),
          role: _role,
          status: _status,
          employeeId: _employeeId.text,
          clearEmployeeId: _employeeId.text.trim().isEmpty,
        );
      } else {
        await widget.usersCubit.createUser(
          name: _name.text,
          email: _email.text,
          phoneNumber: _phone.text,
          employeeId: _employeeId.text.trim().isEmpty ? null : _employeeId.text,
          title: _title.text.trim(),
          department: _department.text.trim(),
          role: _role,
        );
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        showAppSnack(
          context,
          friendlyErrorMessage(e),
          kind: AppSnackKind.error,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
