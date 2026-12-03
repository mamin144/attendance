import 'package:flutter/material.dart';

import '../../../core/company/company_repository.dart';
import '../../../core/company/company_session.dart';
import '../../../core/routes/route_name.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../auth/model/user_model.dart';
import '../company_navigation.dart';

/// Owner-only: choose which company to work in.
class CompanyPickerView extends StatelessWidget {
  CompanyPickerView({
    super.key,
    required this.user,
    CompanyRepository? repository,
  }) : repository = repository ?? CompanyRepository();

  final UserModel user;
  final CompanyRepository repository;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('اختار الشركة')),
      body: StreamBuilder<List<CompanyInfo>>(
        // Owner: every company. Member: only the companies on the account.
        stream: CompanySessionResolver(
          repository: repository,
        ).companiesFor(user),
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
            return AppEmptyState(
              icon: Icons.business_outlined,
              title: 'مفيش شركات لسه',
              hint: user.isOwner ? 'ابدأ بإضافة أول شركة.' : null,
              actionLabel: user.isOwner ? 'إضافة شركة' : null,
              onAction: user.isOwner
                  ? () => Navigator.of(
                      context,
                    ).pushNamed(RouteName.companiesAdmin, arguments: user)
                  : null,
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
                  trailing: const Icon(Icons.chevron_left),
                  onTap: () => enterCompany(context, user: user, company: c),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
