import 'package:socket_io_client/socket_io_client.dart' as IO;

class SocketService {
  static final SocketService _instance = SocketService._internal();
  factory SocketService() => _instance;
  SocketService._internal();

  late IO.Socket socket;

  void connectToServer() {
    // 1. Get your IPv4 from 'ipconfig' (e.g. 192.168.1.15)
    // Replace 'YOUR_PC_IP' below!
    String pcIp = "192.168.x.x"; 

    socket = IO.io('http://$pcIp:5000', <String, dynamic>{
      'transports': ['websocket'],
      'autoConnect': false,
    });

    socket.connect();

    socket.onConnect((_) {
      print('✅ DASHBOARD CONNECTED TO BACKEND');
    });

    // 🏎️ LISTEN FOR LIVE MOVEMENTS
    // This matches the 'vehicleMovement' event in your Node.js Controller
    socket.on('vehicleMovement', (data) {
      print('🚚 LIVE UPDATE: $data');
      // Later: Use a Provider or Bloc here to update your Google Map markers
    });

    socket.onDisconnect((_) => print('❌ DISCONNECTED FROM SERVER'));
  }
}