import 'dart:convert';
import 'dart:io' show Platform;

import 'package:http/http.dart' as http;
import 'package:measure_flutter/measure_flutter.dart';

import '../config.dart';
import '../logic/cart.dart';
import '../logic/delivery_slots.dart';
import '../telemetry/measured_http_client.dart';
import '../telemetry/tracing.dart';
import 'models.dart';

/// Measure's Flutter SDK runs on Android and iOS. Elsewhere (for example a
/// desktop build used for UI work) the app runs untraced.
final measureSupported = Platform.isAndroid || Platform.isIOS;

class ApiException implements Exception {
  ApiException(this.statusCode, this.path);

  final int statusCode;
  final String path;

  @override
  String toString() => 'ApiException($statusCode on $path)';
}

/// Client for the mock backend in `server/rush_server.mjs`.
///
/// Calls that are part of a traced flow take the parent span. Each call gets
/// its own child span, and its `traceparent` header is sent to the backend,
/// so the server log line for a slow request can be found from the dashboard.
class RushApi {
  RushApi({http.Client? client}) : _client = client ?? MeasuredHttpClient();

  final http.Client _client;
  final _base = Uri.parse(AppConfig.apiBaseUrl);

  Future<List<Restaurant>> restaurants() async {
    final json = await _get('/restaurants') as List<dynamic>;
    return [
      for (final r in json) Restaurant.fromJson(r as Map<String, dynamic>),
    ];
  }

  Future<List<MenuItem>> menu(String restaurantId) async {
    final json = await _get('/restaurants/$restaurantId/menu') as List<dynamic>;
    return [for (final m in json) MenuItem.fromJson(m as Map<String, dynamic>)];
  }

  Future<List<Address>> addresses() async {
    final json = await _get('/addresses') as List<dynamic>;
    return [for (final a in json) Address.fromJson(a as Map<String, dynamic>)];
  }

  Future<Quote> quote(Cart cart, {required Span parent}) async {
    final json = await _traced(
      'checkout.quote',
      parent,
      (headers) => _post('/quote', cart.toJson(), headers),
    );
    return Quote.fromJson(json as Map<String, dynamic>);
  }

  Future<Capacity> capacity(String restaurantId, {required Span parent}) async {
    final json = await _traced(
      'checkout.capacity',
      parent,
      (headers) => _get('/restaurants/$restaurantId/capacity', headers),
    );
    return Capacity.fromJson(json as Map<String, dynamic>);
  }

  Future<Order> placeOrder({
    required Cart cart,
    required DeliverySlot slot,
    required Address address,
    required PaymentMethod paymentMethod,
    required String idempotencyKey,
    required Span parent,
  }) async {
    final body = {
      ...cart.toJson(),
      'tip': cart.tip,
      'slot': slot.start.toIso8601String(),
      'addressId': address.id,
      'paymentMethod': paymentMethod.wireName,
    };
    final json = await _traced(
      'order.submit',
      parent,
      (headers) => _post('/orders', body, {
        ...headers,
        'Idempotency-Key': idempotencyKey,
      }),
    );
    return Order.fromJson(json as Map<String, dynamic>);
  }

  Future<List<Order>> orders() async {
    final json = await _get('/orders') as List<dynamic>;
    return [for (final o in json) Order.fromJson(o as Map<String, dynamic>)];
  }

  Future<Order> order(String id) async =>
      Order.fromJson(await _get('/orders/$id') as Map<String, dynamic>);

  Future<Object?> _traced(
    String name,
    Span parent,
    Future<Object?> Function(Map<String, String> headers) call,
  ) async {
    final span = startSpan(name, parent: parent);
    final measure = Measure.instance;
    final headers = <String, String>{
      if (measureSupported)
        measure.getTraceParentHeaderKey(): measure.getTraceParentHeaderValue(
          span,
        ),
    };
    try {
      final result = await call(headers);
      span.setStatus(SpanStatus.ok);
      return result;
    } catch (_) {
      span.setStatus(SpanStatus.error);
      rethrow;
    } finally {
      span.end();
    }
  }

  Future<Object?> _get(String path, [Map<String, String>? headers]) async {
    final response = await _client.get(_base.resolve(path), headers: headers);
    return _decode(response, path);
  }

  Future<Object?> _post(
    String path,
    Object body,
    Map<String, String> headers,
  ) async {
    final response = await _client.post(
      _base.resolve(path),
      headers: {...headers, 'content-type': 'application/json'},
      body: jsonEncode(body),
    );
    return _decode(response, path);
  }

  Object? _decode(http.Response response, String path) {
    if (response.statusCode >= 400) {
      throw ApiException(response.statusCode, path);
    }
    return jsonDecode(utf8.decode(response.bodyBytes));
  }
}
