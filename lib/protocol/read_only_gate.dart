import 'lingbo_protocol.dart';
import 'yanyang_protocol.dart';

/// Last line of defence before a BLE write is sent.
///
/// Vehicle/controller writes are allowed only for whitelisted read requests.
/// The only additional write is Lingbo's encrypted-connection authentication
/// (AT+BOND, six digits) on the dedicated AT characteristic; it must never be
/// sent on the normal FFF2 data characteristic.
class ReadOnlyGate {
  ReadOnlyGate._();

  static bool allowsYanyangBmsWrite(List<int> bytes) {
    return YanyangProtocol.isAllowedReadRequest(bytes);
  }

  static bool allowsLingboDataWrite(List<int> bytes) {
    return LingboProtocol.isAllowedReadRequest(bytes);
  }

  static bool allowsLingboBondWrite(List<int> bytes) {
    return LingboProtocol.isValidBondPayload(bytes);
  }
}
