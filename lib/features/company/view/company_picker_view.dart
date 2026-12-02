import 'package:flutter/material.dart';

import '../../../core/company/company_repository.dart';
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
            return AppEmptyState(
              icon: Icons.business_outlined,
              title: 'مفيش شركات لسه',
              hint: 'ابدأ بإضافة أول شركة.',
              actionLabel: 'إضافة شركة',
              onAction: () => Navigator.of(
                context,
              ).pushNamed(RouteName.companiesAdmin, arguments: user),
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
