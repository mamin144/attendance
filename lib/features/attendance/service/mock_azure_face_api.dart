import 'package:attendance/core/utils/azure_face_api.dart';

/// Mock Azure Face API for testing without credentials
class MockAzureFaceApi implements AzureFaceApi {
  static bool _debugMode = false;

  static void setDebugMode(bool enabled) {
    _debugMode = enabled;
  }

  Future<bool> areCredentialsConfigured() async => true;

  Future<List<String>> detectFaces(List<int> imageBytes) async {
    if (_debugMode) print('🧪 [MOCK] Detecting faces...');
    await Future.delayed(const Duration(seconds: 1)); // Simulate API delay

    // Return list of face IDs (matching real API)
    return ['mock-${DateTime.now().millisecondsSinceEpoch}'];
  }

  Future<double> verifyFaces({
    required String faceId1,
    required String faceId2,
  }) async {
    if (_debugMode) {
      print('🧪 [MOCK] Verifying faces ($faceId1 vs $faceId2)...');
    }
    await Future.delayed(const Duration(seconds: 1)); // Simulate API delay

    // Return confidence score as double (matching real API)
    return 0.92; // ✅ Passes verification (>= 0.6)
  }

  Future<List<Map<String, dynamic>>> findSimilarFace({
    required String queryFaceId,
    required List<String> faceIds,
    double maxNumOfCandidatesReturned = 10,
  }) async {
    if (_debugMode) print('🧪 [MOCK] Finding similar faces...');
    await Future.delayed(const Duration(milliseconds: 500));
    return [
      {'faceId': 'mock-similar-face-id', 'confidence': 0.85},
    ];
  }
}
