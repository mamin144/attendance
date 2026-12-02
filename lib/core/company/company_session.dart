import '../../features/auth/model/user_model.dart';
import 'company_repository.dart';
import 'company_scope.dart';

sealed class CompanyResolution {
  const CompanyResolution();
}

/// The scope is set; the user can enter the app.
class CompanyReady extends CompanyResolution {
  final CompanyInfo company;
  const CompanyReady(this.company);
}

/// The owner must pick a company first.
class CompanyNeedsPicker extends CompanyResolution {
  const CompanyNeedsPicker();
}

/// A non-owner account with no (existing) company: cannot enter.
class CompanyUnlinked extends CompanyResolution {
  const CompanyUnlinked();
}

/// Decides which company a signed-in user works in, and sets
/// [CompanyScope] when that is known. Shared by session restore and the
/// login form so both entry paths behave the same.
class CompanySessionResolver {
  CompanySessionResolver({
    CompanyRepository? repository,
    Future<String?> Function(String uid)? rememberedOwnerCompany,
  }) : _repository = repository ?? CompanyRepository(),
       _rememberedOwnerCompany = rememberedOwnerCompany;

  static const String lookupFailedMessage =
      'تعذّر التحقق من الشركة. حاول تاني.';

  static const String unlinkedMessage =
      'الحساب ده مش مربوط بأي شركة. كلّم الأدمن.';

  final CompanyRepository _repository;
  final Future<String?> Function(String uid)? _rememberedOwnerCompany;

  CompanyRepository get repository => _repository;

  Future<CompanyResolution> resolve(UserModel user) async {
    if (user.isOwner) {
      final remembered = await _rememberedOwnerCompany?.call(user.uid);
      if (remembered != null && remembered.isNotEmpty) {
        final company = await _repository.load(remembered);
        if (company != null) {
          CompanyScope.set(id: company.id, name: company.name);
          return CompanyReady(company);
        }
      }
      CompanyScope.clear();
      return const CompanyNeedsPicker();
    }
    final id = user.companyId;
    if (id == null || id.isEmpty) {
      CompanyScope.clear();
      return const CompanyUnlinked();
    }
    final company = await _repository.load(id);
    if (company == null) {
      CompanyScope.clear();
      return const CompanyUnlinked();
    }
    CompanyScope.set(id: company.id, name: company.name);
    return CompanyReady(company);
  }
}
