// import 'package:cloud_firestore/cloud_firestore.dart';

// class UserPickModel {
//   final String uid;
//   final String name;
//   final String email;
//   final String department;
//   final String title;

//   const UserPickModel({
//     required this.uid,
//     required this.name,
//     required this.email,
//     required this.department,
//     required this.title,
//   });

//   factory UserPickModel.fromFirestore(DocumentSnapshot doc) {
//     final data = doc.data() as Map<String, dynamic>;
//     return UserPickModel(
//       uid: doc.id,
//       name: data['name'] ?? '',
//       email: data['email'] ?? '',
//       department: data['department'] ?? '',
//       title: data['title'] ?? '',
//     );
//   }
// }
