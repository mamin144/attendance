import 'package:flutter/material.dart';

import '../../../core/company/company_repository.dart';
import '../../../core/routes/route_name.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../auth/model/user_model.dart';
import '../company_navigation.dart';

/// Owner-only: list companies, add a company, and open a company's
/// users screen (where its admins and employees are created).
class CompaniesAdminView extends StatelessWidget {
  CompaniesAdminView({
    super.key,
    required this.user,
    CompanyRepository? repository,
  }) : repository = repository ?? CompanyRepository();

  final UserModel user;
  final CompanyRepository repository;

  Future<void> _add(BuildContext context) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _AddCompanyDialog(),
    );
    if (name == null || name.trim().isEmpty) return;
    try {
      await repository.create(name);
      if (context.mounted) {
        showAppSnack(context, 'اتضافت الشركة', kind: AppSnackKind.success);
      }
    } catch (e) {
      if (context.mounted) {
        showAppSnack(
          context,
          'تعذّر إضافة الشركة: $e',
          kind: AppSnackKind.error,
        );
      }
    }
  }

  Future<void> _link(BuildContext context, CompanyInfo company) async {
    final email = await showDialog<String>(
      context: context,
      builder: (_) => _LinkMemberDialog(companyName: company.name),
    );
    if (email == null || email.trim().isEmpty) return;
    try {
      final result = await repository.linkMemberByEmail(email, company.id);
      if (!context.mounted) return;
      final (text, kind) = switch (result) {
        LinkResult.linked => ('اتربط بـ ${company.name}', AppSnackKind.success),
        LinkResult.alreadyMember => (
          'الموظف ده في ${company.name} بالفعل',
          AppSnackKind.info,
        ),
        LinkResult.notFound => (
          'مفيش حساب بالإيميل ده. اعمله من شاشة الموظفين.',
          AppSnackKind.error,
        ),
        LinkResult.owner => ('حساب المالك مش بيتربط بشركة', AppSnackKind.error),
      };
      showAppSnack(context, text, kind: kind);
    } catch (e) {
      if (context.mounted) {
        showAppSnack(context, 'تعذّر الربط: $e', kind: AppSnackKind.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الشركات')),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('addCompany'),
        onPressed: () => _add(context),
        icon: const Icon(Icons.add),
        label: const Text('إضافة شركة'),
      ),
      body: StreamBuilder<List<CompanyInfo>>(
        stream: repository.watchAll(),
        builder: (context, snap) {
          if (snap.hasError) {
            return AppEmptyState(
              icon: Icons.error_outline,
              title: 'تعذّر تحميل الشركات',
              hint: snap.error.toString(),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final companies = snap.data!;
          if (companies.isEmpty) {
            return const AppEmptyState(
              icon: Icons.business_outlined,
              title: 'مفيش شركات لسه',
              hint: 'اضغط "إضافة شركة" تحت.',
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(AppSpacing.md),
            itemCount: companies.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
            itemBuilder: (context, i) {
              final c = companies[i];
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.business),
                  title: Text(c.name),
                  subtitle: const Text('الأدمنز والموظفين من زرار الموظفين'),
                  trailing: Wrap(
                    children: [
                      IconButton(
                        key: Key('companyUsers-${c.id}'),
                        tooltip: 'الموظفين (إنشاء أدمن)',
                        icon: const Icon(Icons.group_add_outlined),
                        onPressed: () => enterCompany(
                          context,
                          user: user,
                          company: c,
                          route: RouteName.adminUsers,
                        ),
                      ),
                      IconButton(
                        key: Key('companyLink-${c.id}'),
                        tooltip: 'ربط موظف موجود بالإيميل',
                        icon: const Icon(Icons.link),
                        onPressed: () => _link(context, c),
                      ),
                      IconButton(
                        key: Key('companyEnter-${c.id}'),
                        tooltip: 'دخول الشركة',
                        icon: const Icon(Icons.login),
                        onPressed: () =>
                            enterCompany(context, user: user, company: c),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// Owns its text controller so it is disposed with the dialog.
class _AddCompanyDialog extends StatefulWidget {
  const _AddCompanyDialog();

  @override
  State<_AddCompanyDialog> createState() => _AddCompanyDialogState();
}

class _AddCompanyDialogState extends State<_AddCompanyDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('إضافة شركة'),
      content: TextField(
        key: const Key('companyName'),
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'اسم الشركة'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}

class _LinkMemberDialog extends StatefulWidget {
  const _LinkMemberDialog({required this.companyName});
  final String companyName;

  @override
  State<_LinkMemberDialog> createState() => _LinkMemberDialogState();
}

class _LinkMemberDialogState extends State<_LinkMemberDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('ربط موظف موجود بـ ${widget.companyName}'),
      content: TextField(
        key: const Key('linkEmail'),
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.emailAddress,
        decoration: const InputDecoration(
          labelText: 'الإيميل',
          helperText: 'بنفس الدور اللي عنده في شركته',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('ربط'),
        ),
      ],
    );
  }
}
