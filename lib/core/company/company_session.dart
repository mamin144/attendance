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
    Future<String?> Function(String uid)? rememberedCompany,
  }) : _repository = repository ?? CompanyRepository(),
       _rememberedCompany = rememberedCompany;

  static const String lookupFailedMessage =
      'تعذّر التحقق من الشركة. حاول تاني.';

  static const String unlinkedMessage =
      'الحساب ده مش مربوط بأي شركة. كلّم الأدمن.';

  final CompanyRepository _repository;
  final Future<String?> Function(String uid)? _rememberedCompany;

  CompanyRepository get repository => _repository;

  Future<CompanyResolution> resolve(UserModel user) async {
    final remembered = await _rememberedCompany?.call(user.uid);
    if (user.isOwner) {
      if (remembered != null && remembered.isNotEmpty) {
        final company = await _repository.load(remembered);
        if (company != null) return _enter(company);
      }
      CompanyScope.clear();
      return const CompanyNeedsPicker();
    }
    // A member works only in the companies listed on their account;
    // deleted companies are skipped.
    final companies = <CompanyInfo>[
      for (final id in user.companyIds) ?await _repository.load(id),
    ];
    if (companies.isEmpty) {
      CompanyScope.clear();
      return const CompanyUnlinked();
    }
    if (companies.length == 1) return _enter(companies.single);
    for (final c in companies) {
      if (c.id == remembered) return _enter(c);
    }
    CompanyScope.clear();
    return const CompanyNeedsPicker();
  }

  /// The companies [user] may pick from (owner: all, member: their own).
  Stream<List<CompanyInfo>> companiesFor(UserModel user) async* {
    if (user.isOwner) {
      yield* _repository.watchAll();
      return;
    }
    yield [
      for (final id in user.companyIds) ?await _repository.load(id),
    ];
  }

  CompanyResolution _enter(CompanyInfo company) {
    CompanyScope.set(id: company.id, name: company.name);
    return CompanyReady(company);
  }
}
