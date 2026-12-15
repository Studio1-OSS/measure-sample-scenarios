import 'package:http/http.dart' as http;
import 'package:measure_flutter/measure_flutter.dart';

/// An `http` client that reports every request to Measure.
///
/// Measure tracks Dio through the `measure_dio` interceptor. For the `http`
/// package we call `trackHttpEvent` ourselves. Times come from
/// `Measure.instance.getCurrentTime()` so durations stay correct even if the
/// device clock changes mid-request.
class MeasuredHttpClient extends http.BaseClient {
  MeasuredHttpClient([http.Client? inner]) : _inner = inner ?? http.Client();

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final measure = Measure.instance;
    final startTime = measure.getCurrentTime();
    try {
      final response = await _inner.send(request);
      measure.trackHttpEvent(
        url: request.url.toString(),
        method: HttpMethod.fromString(request.method),
        startTime: startTime,
        endTime: measure.getCurrentTime(),
        statusCode: response.statusCode,
        client: 'package:http',
      );
      return response;
    } catch (error) {
      measure.trackHttpEvent(
        url: request.url.toString(),
        method: HttpMethod.fromString(request.method),
        startTime: startTime,
        endTime: measure.getCurrentTime(),
        failureReason: error.runtimeType.toString(),
        failureDescription: error.toString(),
        client: 'package:http',
      );
      rethrow;
    }
  }

  @override
  void close() => _inner.close();
}
