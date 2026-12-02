import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

import '../config/constants.dart';

class CompanyInfo extends Equatable {
  final String id;
  final String name;

  const CompanyInfo({required this.id, required this.name});

  @override
  List<Object?> get props => [id, name];
}

/// Reads and creates `companies/{companyId}` documents.
class CompanyRepository {
  CompanyRepository({FirebaseFirestore? firestore})
    : _firestoreOverride = firestore;

  final FirebaseFirestore? _firestoreOverride;
  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _companies =>
      _firestore.collection(AppConstants.companiesCollection);

  static CompanyInfo _fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) =>
      CompanyInfo(id: doc.id, name: (doc.data()?['name'] as String?) ?? doc.id);

  Future<CompanyInfo?> load(String id) async {
    final doc = await _companies.doc(id).get();
    return doc.exists ? _fromDoc(doc) : null;
  }

  Stream<List<CompanyInfo>> watchAll() => _companies
      .orderBy('name')
      .snapshots()
      .map((s) => s.docs.map(_fromDoc).toList());

  /// Owner-only (enforced by the rules).
  Future<CompanyInfo> create(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) throw ArgumentError.value(name, 'name', 'empty');
    final ref = _companies.doc();
    await ref.set({'name': clean, 'createdAt': FieldValue.serverTimestamp()});
    return CompanyInfo(id: ref.id, name: clean);
  }
}
