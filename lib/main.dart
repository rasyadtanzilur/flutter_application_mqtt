import 'package:flutter/material.dart';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:fl_chart/fl_chart.dart'; // Library Grafik
import 'dart:convert';
import 'dart:async';
import 'package:flutter/foundation.dart'; // Untuk debugPrint

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'IoT Super Monitor',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFF5F5F5),
      ),
      home: const IoTSuperPage(),
    );
  }
}

class IoTSuperPage extends StatefulWidget {
  const IoTSuperPage({super.key});

  @override
  State<IoTSuperPage> createState() => _IoTSuperPageState();
}

class _IoTSuperPageState extends State<IoTSuperPage> {
  // --- VARIABEL MQTT ---
  MqttServerClient? client;
  String connectionStatus = 'Disconnected';
  bool isConnected = false;
  
  // Data Sensor & Kontrol
  double temperature = 0.0;
  double humidity = 0.0;
  
  // Status Lampu
  bool ledState = false; // LED 1
  bool led2State = false; // LED 2 BARU

  // Data untuk Grafik
  List<FlSpot> tempSpots = [];
  List<FlSpot> humSpots = [];
  double timeCounter = 0;

  // Controller Input (Default values sesuai server Anda)
  final TextEditingController brokerCtrl = TextEditingController(text: '192.168.159.150');
  final TextEditingController portCtrl = TextEditingController(text: '1883');
  final TextEditingController userCtrl = TextEditingController(text: 'mqtt');
  final TextEditingController passCtrl = TextEditingController(text: 'rasyad');
  final TextEditingController clientCtrl = TextEditingController(text: 'flutter_super_app');

  // Topik MQTT
  final String topicSensor = 'polines/data/sensor';
  final String topicLed1 = 'polines/data/led';   // LED 1
  final String topicLed2 = 'polines/data/led2';  // LED 2

  // --- FUNGSI MQTT ---
  
  Future<void> connectMQTT() async {
    if (isConnected) return;

    setState(() => connectionStatus = 'Connecting...');

    client = MqttServerClient(brokerCtrl.text, clientCtrl.text);
    client!.port = int.parse(portCtrl.text);
    client!.keepAlivePeriod = 60;
    client!.logging(on: false);
    client!.onDisconnected = _onDisconnected;

    final connMess = MqttConnectMessage()
        .withClientIdentifier(clientCtrl.text)
        .startClean()
        .withWillQos(MqttQos.atLeastOnce);

    if (userCtrl.text.isNotEmpty) {
      connMess.authenticateAs(userCtrl.text, passCtrl.text);
    }
    client!.connectionMessage = connMess;

    try {
      await client!.connect();
    } catch (e) {
      debugPrint('Error connecting: $e');
      _disconnect();
      return;
    }

    if (client!.connectionStatus!.state == MqttConnectionState.connected) {
      setState(() {
        isConnected = true;
        connectionStatus = 'Connected';
      });
      
      // Subscribe ke Sensor
      client!.subscribe(topicSensor, MqttQos.atMostOnce);
      
      // Listener Pesan Masuk
      client!.updates!.listen((List<MqttReceivedMessage<MqttMessage?>>? c) {
        final recMess = c![0].payload as MqttPublishMessage;
        final pt = MqttPublishPayload.bytesToStringAsString(recMess.payload.message);
        _handleMessage(c[0].topic, pt);
      });
    } else {
      _disconnect();
    }
  }

  void _disconnect() {
    try {
      client?.disconnect();
    } catch (e) {
      debugPrint('Gagal putus koneksi: $e');
    }
    _onDisconnected();
  }

  void _onDisconnected() {
    setState(() {
      isConnected = false;
      connectionStatus = 'Disconnected';
    });
  }

  void _handleMessage(String topic, String message) {
    if (topic == topicSensor) {
      try {
        final data = jsonDecode(message);
        double t = (data['temperature'] as num).toDouble();
        double h = (data['humidity'] as num).toDouble();

        setState(() {
          temperature = t;
          humidity = h;
          
          if (tempSpots.length > 20) {
            tempSpots.removeAt(0);
            humSpots.removeAt(0);
          }
          tempSpots.add(FlSpot(timeCounter, t));
          humSpots.add(FlSpot(timeCounter, h));
          timeCounter++;
        });
      } catch (e) {
        debugPrint("Error parse JSON: $e");
      }
    }
  }

  // Fungsi Toggle LED 1
  void toggleLed(bool value) {
    if (!isConnected) return;
    setState(() => ledState = value);
    _publishLed(topicLed1, value);
  }

  // Fungsi Toggle LED 2
  void toggleLed2(bool value) {
    if (!isConnected) return;
    setState(() => led2State = value);
    // Payload JSON harus {"led2": true}
    final builder = MqttClientPayloadBuilder();
    builder.addString(jsonEncode({'led2': value})); 
    client!.publishMessage(topicLed2, MqttQos.atLeastOnce, builder.payload!);
  }

  // (No LED 3) only two lamps are used in this app.

  // Helper kirim pesan LED 1
  void _publishLed(String topic, bool value) {
    final builder = MqttClientPayloadBuilder();
    builder.addString(jsonEncode({'led': value}));
    client!.publishMessage(topic, MqttQos.atLeastOnce, builder.payload!);
  }

  // --- UI BUILDER ---

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text("2 Lampu IoT Control", style: TextStyle(fontWeight: FontWeight.bold)),
          centerTitle: true,
          bottom: const TabBar(
            indicatorColor: Colors.deepPurple,
            labelColor: Colors.deepPurple,
            unselectedLabelColor: Colors.grey,
            tabs: [
              Tab(text: "Control"),
              Tab(text: "History"),
              Tab(text: "Settings"),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 16.0),
              child: Icon(Icons.circle, 
                color: isConnected ? Colors.green : Colors.red, size: 14),
            )
          ],
        ),
        body: TabBarView(
          children: [
            _buildControlTab(),
            _buildHistoryTab(),
            _buildSettingsTab(),
          ],
        ),
      ),
    );
  }

  // --- TAB 1: CONTROL ---
  Widget _buildControlTab() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _buildCard(
          child: Row(
            children: [
              Icon(Icons.circle, color: isConnected ? Colors.green : Colors.grey),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("Connection Status", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  Text(connectionStatus, style: TextStyle(color: isConnected ? Colors.green : Colors.grey)),
                ],
              )
            ],
          ),
        ),
        const SizedBox(height: 15),

        // --- KARTU KONTROL DEVICE (DUA LAMPU) ---
        const Text("Device Control", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 10),
        _buildCard(
          child: Column(
            children: [
              // Baris Lampu 1 (Original)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.lightbulb, color: Colors.orange),
                      SizedBox(width: 10),
                      Text("Lampu 1 (Utama)", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                    ],
                  ),
                  Switch(
                    value: ledState, 
                    onChanged: isConnected ? toggleLed : null,
                    activeTrackColor: Colors.deepPurple, 
                  )
                ],
              ),
              const Divider(), // Pemisah
              // Baris Lampu 2 (Tugas No. 7)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.lightbulb_outline, color: Colors.blueAccent),
                      SizedBox(width: 10),
                      Text("Lampu 2 (Tugas)", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                    ],
                  ),
                  Switch(
                    value: led2State, 
                    onChanged: isConnected ? toggleLed2 : null, 
                    activeTrackColor: Colors.blueAccent,
                  )
                ],
              ),
              // Only two lamp controls are shown
            ],
          )
        ),
        const SizedBox(height: 20),

        // Kartu Sensor
        const Text("Sensor Readings", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 10),
        _buildCard(
          child: Column(
            children: [
              _buildSensorRow("Temperature", "$temperature °C", Icons.thermostat, Colors.red),
              const Divider(),
              _buildSensorRow("Humidity", "$humidity %", Icons.water_drop, Colors.blue),
            ],
          )
        ),
      ],
    );
  }

  Widget _buildSensorRow(String label, String value, IconData icon, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(children: [
            Icon(icon, color: color),
            const SizedBox(width: 10),
            Text(label, style: const TextStyle(fontSize: 16)),
          ]),
          Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  // --- TAB 2: HISTORY (GRAFIK) ---
  Widget _buildHistoryTab() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _buildCard(
          color: Colors.purple[50],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text("Suggestions", style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 5),
              Text(temperature > 35 
                  ? "Warning: Temperature is high! Check cooling." 
                  : "Temperature is normal.", 
                  style: TextStyle(color: temperature > 35 ? Colors.red : Colors.deepPurple)),
            ],
          )
        ),
        const SizedBox(height: 20),
        const Text("Temperature Over Time", style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Container(
          height: 200,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
          child: LineChart(
            LineChartData(
              gridData: const FlGridData(show: true),
              titlesData: const FlTitlesData(show: false),
              borderData: FlBorderData(show: true, border: Border.all(color: const Color(0xff37434d), width: 1)),
              lineBarsData: [
                LineChartBarData(
                  spots: tempSpots,
                  isCurved: true,
                  color: Colors.red,
                  barWidth: 3,
                  belowBarData: BarAreaData(show: true, color: Colors.red.withValues(alpha: 0.3)),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        const Text("Humidity Over Time", style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 10),
        Container(
          height: 200,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
          child: LineChart(
            LineChartData(
              gridData: const FlGridData(show: true),
              titlesData: const FlTitlesData(show: false),
              borderData: FlBorderData(show: true, border: Border.all(color: const Color(0xff37434d), width: 1)),
              lineBarsData: [
                LineChartBarData(
                  spots: humSpots,
                  isCurved: true,
                  color: Colors.blue,
                  barWidth: 3,
                  belowBarData: BarAreaData(show: true, color: Colors.blue.withValues(alpha: 0.3)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // --- TAB 3: SETTINGS ---
  Widget _buildSettingsTab() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text("MQTT Broker Settings", style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 20),
        _buildInput(brokerCtrl, "Broker Host/IP", Icons.dns),
        const SizedBox(height: 15),
        _buildInput(portCtrl, "Port", Icons.numbers),
        const SizedBox(height: 15),
        _buildInput(userCtrl, "Username (Optional)", Icons.person),
        const SizedBox(height: 15),
        _buildInput(passCtrl, "Password (Optional)", Icons.lock, isObscure: true),
        const SizedBox(height: 15),
        _buildInput(clientCtrl, "Client ID", Icons.badge),
        const SizedBox(height: 30),
        
        ElevatedButton(
          onPressed: isConnected ? null : connectMQTT,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.deepPurple,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 15),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))
          ),
          child: const Text("SAVE & CONNECT", style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        ),
        
        if (connectionStatus != 'Disconnected') 
          Padding(
            padding: const EdgeInsets.only(top: 15),
            child: OutlinedButton(
              onPressed: _disconnect,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.red,
                side: const BorderSide(color: Colors.red),
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))
              ),
              child: const Text("DISCONNECT / BATALKAN"),
            ),
          )
      ],
    );
  }

  // --- WIDGET HELPER (Agar kode rapi) ---
  Widget _buildCard({required Widget child, Color? color}) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: color ?? Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.grey.withValues(alpha: 0.1),
            spreadRadius: 2,
            blurRadius: 5,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _buildInput(TextEditingController ctrl, String label, IconData icon, {bool isObscure = false}) {
    return TextField(
      controller: ctrl,
      obscureText: isObscure,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: Colors.deepPurple),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.deepPurple, width: 2),
        ),
      ),
    );
  }
}