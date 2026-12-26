import 'package:flutter_test/flutter_test.dart';
import 'package:kevin_sign_in/src/addresses.dart';

void main() {
  test('a typed address gets https and loses its last slash', () {
    expect(cleanKevinAddress(' kevin.example.com/ '), 'https://kevin.example.com');
    expect(cleanKevinAddress('https://kevin.example.com'), 'https://kevin.example.com');
  });

  test('only plain https addresses are safe', () {
    expect(isSafeServerAddress('https://kevin.example.com'), isTrue);
    expect(isSafeServerAddress('http://kevin.example.com'), isFalse);
    expect(isSafeServerAddress('https://kevin.example.com@other.example'), isFalse);
    expect(isSafeServerAddress('https://kevin'), isFalse);
    expect(isSafeServerAddress('https://kevin.example.com?next=other'), isFalse);
  });

  test('the address of a service comes from the server list', () {
    const serverList = '{"calendar": "https://calendar.example.com/"}';

    expect(listedServiceAddress(serverList, 'calendar'), 'https://calendar.example.com');
  });

  test('a list without a safe service address gives nothing', () {
    expect(listedServiceAddress('{}', 'calendar'), isNull);
    expect(listedServiceAddress('<html>', 'calendar'), isNull);
    expect(listedServiceAddress('{"calendar": "http://calendar.example.com"}', 'calendar'), isNull);
  });
}
