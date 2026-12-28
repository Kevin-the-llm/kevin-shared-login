// The server's addresses. The person types Kevin's address once, like
// "kevin.example.com". Kevin's server lists where each app's service is, at
// /.well-known/kevin. The app never guesses a host name.
import 'dart:convert';

/// Where Kevin's server lists its other servers. No login is needed.
const serverListPath = '/.well-known/kevin';

/// Kevin's address as the person typed it, with https:// in front and no
/// slash at the end.
String cleanKevinAddress(String typedAddress) {
  var address = typedAddress.trim();
  if (!address.contains('://')) address = 'https://$address';
  return _withoutSlashAtEnd(address);
}

/// True if [address] is a plain https address with a dot in its host.
///
/// A login goes to this address, so "https://kevin.example.com@other.example",
/// which leads to other.example, is refused.
bool isSafeServerAddress(String address) {
  final url = Uri.tryParse(address);
  if (url == null || url.scheme != 'https') return false;
  if (!url.host.contains('.') || url.host.endsWith('.')) return false;
  return url.userInfo.isEmpty && !url.hasQuery && !url.hasFragment;
}

/// The address of [serviceName], like "calendar", in the body of Kevin's server
/// list. Null if the list has none that is safe.
String? listedServiceAddress(String serverListBody, String serviceName) {
  final address = _readServerList(serverListBody)?[serviceName];
  if (address is! String || !isSafeServerAddress(address)) return null;
  return _withoutSlashAtEnd(address);
}

/// Whether the body is Kevin's server list and doesn't name [serviceName]. A page
/// from a proxy is no list, so it says nothing about the service.
bool isServiceUnlisted(String serverListBody, String serviceName) {
  final serverList = _readServerList(serverListBody);
  return serverList != null && !serverList.containsKey(serviceName);
}

/// Returns null for anything but a JSON object.
Map<String, Object?>? _readServerList(String body) {
  final Object? serverList;
  try {
    serverList = jsonDecode(body);
  } on FormatException {
    return null;
  }
  return serverList is Map<String, Object?> ? serverList : null;
}

String _withoutSlashAtEnd(String address) => address.replaceAll(RegExp(r'/+$'), '');
