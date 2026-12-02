import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/utils/app_exceptions.dart';

/// Exception for Azure Face API errors
class AzureFaceException extends AppException {
  final String? azureErrorCode;

  AzureFaceException({
    required super.message,
    this.azureErrorCode,
    Exception? super.originalException,
  }) : super(
         code: azureErrorCode ?? 'AZURE_FACE_ERROR',
       );
}

/// Utilities for Azure Face API integration
class AzureFaceApi {
  static final String _apiKey = AppConstants.azureFaceApiKey;
  static final String _endpoint = AppConstants.azureFaceApiEndpoint;
  static final String _apiVersion = AppConstants.azureFaceApiVersion;

  /// Detect faces in an image
  /// Returns list of face IDs detected
  static Future<List<String>> detectFaces(Uint8List imageBytes) async {
    try {
      if (imageBytes.isEmpty) {
        throw AzureFaceException(
          message: 'Image is empty. Please provide a valid image.',
        );
      }

      final url = Uri.parse(
        '$_endpoint/face/$_apiVersion/detect?returnFaceId=true&returnFaceAttributes=qualityForRecognition',
      );

      final response = await http
          .post(
            url,
            headers: {
              'Ocp-Apim-Subscription-Key': _apiKey,
              'Content-Type': 'application/octet-stream',
            },
            body: imageBytes,
          )
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw AzureFaceException(
              message: 'Face detection timed out. Please try again.',
            ),
          );

      if (response.statusCode == 200) {
        final List<dynamic> faces = jsonDecode(response.body);

        if (faces.isEmpty) {
          throw AzureFaceException(
            message:
                'No faces detected in the image. Please try again with a clear face image.',
          );
        }

        // Filter faces with good quality
        final validFaces = faces.where((face) {
          final qualityForRecognition =
              face['faceAttributes']?['qualityForRecognition'];
          return qualityForRecognition == 'high' ||
              qualityForRecognition == 'medium';
        }).toList();

        if (validFaces.isEmpty) {
          throw AzureFaceException(
            message:
                'Face quality is too low for recognition. Please try again with better lighting.',
          );
        }

        return (validFaces)
            .map((face) => face['faceId'] as String)
            .toList();
      } else {
        final errorBody = jsonDecode(response.body);
        throw AzureFaceException(
          message:
              errorBody['error']?['message'] ??
              'Face detection failed. Please try again.',
          azureErrorCode: errorBody['error']?['code'],
          originalException: Exception(response.body),
        );
      }
    } on AzureFaceException {
      rethrow;
    } catch (e) {
      throw AzureFaceException(
        message: 'Face detection error. ${friendlyErrorMessage(e)}',
        originalException: e as Exception?,
      );
    }
  }

  /// Verify if two faces match
  /// Returns confidence score (0.0 to 1.0)
  static Future<double> verifyFaces({
    required String faceId1,
    required String faceId2,
  }) async {
    try {
      final url = Uri.parse('$_endpoint/face/$_apiVersion/verify');

      final response = await http
          .post(
            url,
            headers: {
              'Ocp-Apim-Subscription-Key': _apiKey,
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'faceId1': faceId1, 'faceId2': faceId2}),
          )
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw AzureFaceException(
              message: 'Face verification timed out.',
            ),
          );

      if (response.statusCode == 200) {
        final result = jsonDecode(response.body);
        return (result['confidence'] as num).toDouble();
      } else {
        final errorBody = jsonDecode(response.body);
        throw AzureFaceException(
          message:
              errorBody['error']?['message'] ?? 'Face verification failed.',
          azureErrorCode: errorBody['error']?['code'],
          originalException: Exception(response.body),
        );
      }
    } on AzureFaceException {
      rethrow;
    } catch (e) {
      throw AzureFaceException(
        message: 'Verification error. ${friendlyErrorMessage(e)}',
        originalException: e as Exception?,
      );
    }
  }

  /// Find similar faces
  /// Returns list of face IDs similar to the query
  static Future<List<Map<String, dynamic>>> findSimilarFace({
    required String queryFaceId,
    required List<String> faceIds,
    double maxNumOfCandidatesReturned = 10,
  }) async {
    try {
      if (faceIds.isEmpty) {
        return [];
      }

      final url = Uri.parse('$_endpoint/face/$_apiVersion/findsimilars');

      final response = await http
          .post(
            url,
            headers: {
              'Ocp-Apim-Subscription-Key': _apiKey,
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'faceId': queryFaceId,
              'faceIds': faceIds,
              'maxNumOfCandidatesReturned': maxNumOfCandidatesReturned,
            }),
          )
          .timeout(
            const Duration(seconds: 30),
            onTimeout: () => throw AzureFaceException(
              message: 'Similar face search timed out.',
            ),
          );

      if (response.statusCode == 200) {
        final List<dynamic> results = jsonDecode(response.body);
        return results
            .map(
              (result) => {
                'faceId': result['faceId'] as String,
                'confidence': (result['confidence'] as num).toDouble(),
              },
            )
            .toList();
      } else {
        final errorBody = jsonDecode(response.body);
        throw AzureFaceException(
          message:
              errorBody['error']?['message'] ?? 'Similar face search failed.',
          azureErrorCode: errorBody['error']?['code'],
          originalException: Exception(response.body),
        );
      }
    } on AzureFaceException {
      rethrow;
    } catch (e) {
      throw AzureFaceException(
        message: 'Search error. ${friendlyErrorMessage(e)}',
        originalException: e as Exception?,
      );
    }
  }

  /// Check if credentials are configured
  static bool areCredentialsConfigured() {
    return _apiKey != 'YOUR_AZURE_API_KEY' &&
        _endpoint != 'YOUR_AZURE_ENDPOINT' &&
        _apiKey.isNotEmpty &&
        _endpoint.isNotEmpty;
  }
}
