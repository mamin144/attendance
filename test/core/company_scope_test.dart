import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/company/company_scope.dart';

void main() {
  tearDown(CompanyScope.clear);

  test('requireId throws StateError when unset', () {
    CompanyScope.clear();
    expect(() => CompanyScope.requireId, throwsA(isA<StateError>()));
    expect(CompanyScope.currentId, isNull);
  });

  test('set exposes id and name', () {
    CompanyScope.set(id: 'A', name: 'Company A');
    expect(CompanyScope.requireId, 'A');
    expect(CompanyScope.currentName, 'Company A');
  });

  test("companyPath('A', 'attendance') == 'companies/A/attendance'", () {
    expect(companyPath('A', 'attendance'), 'companies/A/attendance');
  });

  test('companyPath rejects empty or slash-containing ids', () {
    expect(() => companyPath('', 'attendance'), throwsArgumentError);
    expect(() => companyPath('A/B', 'attendance'), throwsArgumentError);
  });

  test("companyStoragePath('A','chat/x.png') == 'companies/A/chat/x.png'", () {
    expect(companyStoragePath('A', 'chat/x.png'), 'companies/A/chat/x.png');
  });

  test('set then clear emits [A, null] on changes', () async {
    final events = <String?>[];
    final sub = CompanyScope.changes.listen(events.add);
    CompanyScope.set(id: 'A', name: 'A');
    CompanyScope.clear();
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    expect(events, ['A', null]);
  });
}
