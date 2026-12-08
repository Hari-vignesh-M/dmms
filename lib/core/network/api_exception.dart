class ApiException implements Exception {
  ApiException(this.message, {this.status});
  final String message;
  final int? status;

  bool get isForbidden => status == 403;
  bool get isUnauthorized => status == 401;

  @override
  String toString() => message;
}
