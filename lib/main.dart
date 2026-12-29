
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

void main() => runApp(const TruckRouteApp());

class TruckRouteApp extends StatelessWidget {
  const TruckRouteApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'TruckRoute UAE',
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF087E75),
          ),
          useMaterial3: true,
        ),
        home: const MapHomePage(),
      );
}

class RouteStepInfo {
  final LatLng point;
  final String instruction;
  final double distance;

  const RouteStepInfo(this.point, this.instruction, this.distance);
}

class MapHomePage extends StatefulWidget {
  const MapHomePage({super.key});

  @override
  State<MapHomePage> createState() => _MapHomePageState();
}

class _MapHomePageState extends State<MapHomePage> {
  final MapController _mapController = MapController();
  final TextEditingController _fromController = TextEditingController();
  final TextEditingController _toController = TextEditingController();
  final TextEditingController _weightController = TextEditingController();
  final TextEditingController _heightController = TextEditingController();
  final FlutterTts _tts = FlutterTts();

  static const LatLng _uaeCenter = LatLng(24.4539, 54.3773);
  static const Color _brand = Color(0xFF087E75);

  String _vehicle = 'Heavy truck';
  LatLng? _start;
  LatLng? _destination;
  LatLng? _current;

  List<LatLng> _routePoints = [];
  List<RouteStepInfo> _steps = [];

  int _stepIndex = 0;
  double _routeDistance = 0;
  double _routeDuration = 0;

  bool _busy = false;
  bool _selectStartOnMap = false;
  bool _navigationActive = false;
  bool _followGps = true;
  bool _voiceNavigation = true;
  bool _speedAlerts = true;

  StreamSubscription<Position>? _positionSubscription;

  DateTime _lastGpsWarning =
      DateTime.fromMillisecondsSinceEpoch(0);

  bool get _isHeavy =>
      _vehicle.toLowerCase().contains('truck') ||
      _vehicle.toLowerCase().contains('bus') ||
      _vehicle.toLowerCase().contains('trailer') ||
      _vehicle.toLowerCase().contains('coach');

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _fromController.dispose();
    _toController.dispose();
    _weightController.dispose();
    _heightController.dispose();
    _tts.stop();
    super.dispose();
  }

  void _message(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message)),
      );
  }

  String _coordinateText(LatLng p) =>
      '${p.latitude.toStringAsFixed(5)}, '
      '${p.longitude.toStringAsFixed(5)}';

  Future<bool> _ensureLocationPermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      _message('Please turn on GPS / Location.');
      return false;
    }

    var permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      _message('Allow location permission in phone settings.');
      return false;
    }

    return true;
  }

  Future<void> _useCurrentLocation({
    bool moveMap = true,
  }) async {
    if (!await _ensureLocationPermission()) return;

    setState(() => _busy = true);

    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      final point = LatLng(p.latitude, p.longitude);

      if (!mounted) return;

      setState(() {
        _current = point;
        _start = point;
        _fromController.text = _coordinateText(point);
      });

      if (moveMap) {
        _mapController.move(point, 15);
      }
    } catch (_) {
      _message('GPS location could not be found.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _searchPlace(
    String query,
    bool isStart,
  ) async {
    final q = query.trim();

    if (q.isEmpty) {
      _message('Enter a UAE place name or coordinates.');
      return;
    }

    final parts = q.split(',');

    if (parts.length == 2) {
      final lat = double.tryParse(parts[0].trim());
      final lon = double.tryParse(parts[1].trim());

      if (lat != null &&
          lon != null &&
          lat >= -90 &&
          lat <= 90 &&
          lon >= -180 &&
          lon <= 180) {
        _setPoint(LatLng(lat, lon), isStart);
        return;
      }
    }

    setState(() => _busy = true);

    try {
      final uri = Uri.https(
        'nominatim.openstreetmap.org',
        '/search',
        {
          'q': q,
          'format': 'jsonv2',
          'limit': '1',
          'countrycodes': 'ae',
        },
      );

      final response = await http.get(
        uri,
        headers: const {
          'User-Agent': 'TruckRouteUAE/3.0',
        },
      ).timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        _message('Place search is unavailable.');
        return;
      }

      final results = jsonDecode(response.body) as List<dynamic>;

      if (results.isEmpty) {
        _message('Place not found in UAE.');
        return;
      }

      final result = results.first as Map<String, dynamic>;

      _setPoint(
        LatLng(
          double.parse(result['lat'].toString()),
          double.parse(result['lon'].toString()),
        ),
        isStart,
      );
    } catch (_) {
      _message('Search failed. Check internet connection.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _setPoint(LatLng point, bool isStart) {
    setState(() {
      if (isStart) {
        _start = point;
        _fromController.text = _coordinateText(point);
      } else {
        _destination = point;
        _toController.text = _coordinateText(point);
      }

      _routePoints = [];
      _steps = [];
      _navigationActive = false;
    });

    _mapController.move(point, 14);
  }

  void _onMapTap(
    TapPosition tapPosition,
    LatLng point,
  ) {
    _setPoint(point, _selectStartOnMap);

    _message(
      _selectStartOnMap
          ? 'Start point selected.'
          : 'Destination selected.',
    );
  }

  String _maneuverText(
    Map<String, dynamic> maneuver,
    String road,
  ) {
    final type = (maneuver['type'] ?? 'continue').toString();
    final modifier = (maneuver['modifier'] ?? '').toString();

    String action;

    switch (type) {
      case 'depart':
        action = 'Start';
        break;
      case 'arrive':
        action = 'You have arrived';
        break;
      case 'turn':
        action = 'Turn ${modifier.isEmpty ? 'ahead' : modifier}';
        break;
      case 'new name':
        action = 'Continue';
        break;
      case 'merge':
        action = 'Merge ${modifier.isEmpty ? 'ahead' : modifier}';
        break;
      case 'on ramp':
        action = 'Take the ramp';
        break;
      case 'off ramp':
        action = 'Take the exit ramp';
        break;
      case 'fork':
        action = 'At the fork, keep ${modifier.isEmpty ? 'ahead' : modifier}';
        break;
      case 'roundabout':
      case 'rotary':
        action = 'Enter the roundabout';
        break;
      case 'end of road':
        action = 'At the end of the road, turn ${modifier.isEmpty ? 'ahead' : modifier}';
        break;
      default:
        action = 'Continue';
    }

    return road.isEmpty ? action : '$action onto $road';
  }

  Future<void> _buildRoute() async {
    if (_start == null) {
      await _useCurrentLocation();

      if (_start == null) return;
    }

    if (_destination == null) {
      _message('Please search for a destination first.');
      return;
    }

    setState(() => _busy = true);

    try {
      final a = _start!;
      final b = _destination!;

      final uri = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${a.longitude},${a.latitude};'
        '${b.longitude},${b.latitude}'
        '?overview=full&geometries=geojson&steps=true',
      );

      final response = await http.get(uri).timeout(
        const Duration(seconds: 30),
      );

      if (response.statusCode != 200) {
        _message('Route service is unavailable.');
        return;
      }

      final data = jsonDecode(response.body)
          as Map<String, dynamic>;

      if (data['code'] != 'Ok' ||
          (data['routes'] as List).isEmpty) {
        _message('No route found.');
        return;
      }

      final route = (data['routes'] as List).first
          as Map<String, dynamic>;

      final geometry =
          route['geometry']['coordinates'] as List<dynamic>;

      final points = geometry.map((c) {
        return LatLng(
          (c[1] as num).toDouble(),
          (c[0] as num).toDouble(),
        );
      }).toList();

      final steps = <RouteStepInfo>[];

      for (final leg in route['legs'] as List<dynamic>) {
        for (final step in leg['steps'] as List<dynamic>) {
          final s = step as Map<String, dynamic>;
          final m = s['maneuver'] as Map<String, dynamic>;
          final loc = m['location'] as List<dynamic>;
          final road = (s['name'] ?? '').toString();

          steps.add(
            RouteStepInfo(
              LatLng(
                (loc[1] as num).toDouble(),
                (loc[0] as num).toDouble(),
              ),
              _maneuverText(m, road),
              (s['distance'] as num?)?.toDouble() ?? 0,
            ),
          );
        }
      }

      if (!mounted) return;

      setState(() {
        _routePoints = points;
        _steps = steps;
        _stepIndex = steps.length > 1 ? 1 : 0;
        _routeDistance =
            (route['distance'] as num).toDouble();
        _routeDuration =
            (route['duration'] as num).toDouble();
        _navigationActive = false;
      });

      if (points.isNotEmpty) {
        final bounds = LatLngBounds.fromPoints(points);

        _mapController.fitCamera(
          CameraFit.bounds(
            bounds: bounds,
            padding: const EdgeInsets.all(45),
          ),
        );
      }

      _message('Route ready. Check road signs and restrictions.');
    } catch (_) {
      _message('Could not calculate route. Check internet.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _currentInstruction => _steps.isEmpty
      ? 'Follow the route.'
      : _steps[
          _stepIndex.clamp(0, _steps.length - 1).toInt()
        ].instruction;

  Future<void> _startNavigation() async {
    if (_routePoints.isEmpty) {
      await _buildRoute();

      if (_routePoints.isEmpty) return;
    }

    if (!await _ensureLocationPermission()) return;

    setState(() {
      _navigationActive = true;
      _followGps = true;
    });

    if (_voiceNavigation) {
      await _tts.setLanguage('en-US');
      await _tts.setSpeechRate(0.48);
      await _tts.speak(
        'Navigation started. $_currentInstruction',
      );
    }

    await _positionSubscription?.cancel();

    _positionSubscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 8,
      ),
    ).listen(
      _onPosition,
      onError: (_) {
        _message('GPS tracking stopped. Check permissions.');
      },
    );

    _message('Navigation started inside TruckRoute UAE.');
  }

  void _onPosition(Position position) {
    final point = LatLng(
      position.latitude,
      position.longitude,
    );

    if (!mounted) return;

    setState(() => _current = point);

    if (_navigationActive && _steps.isNotEmpty) {
      final step = _steps[
        _stepIndex.clamp(0, _steps.length - 1).toInt()
      ];

      final distance = const Distance().as(
        LengthUnit.Meter,
        point,
        step.point,
      );

      if (distance < 55 && _stepIndex < _steps.length - 1) {
        setState(() => _stepIndex++);

        if (_voiceNavigation) {
          _tts.speak(_currentInstruction);
        }
      }

      if (position.speed >= 0 &&
          _speedAlerts &&
          position.speed * 3.6 > 130) {
        final now = DateTime.now();

        if (now.difference(_lastGpsWarning).inSeconds > 45) {
          _lastGpsWarning = now;
          _message('Speed alert: check the posted speed limit.');
        }
      }
    }

    if (_navigationActive && _followGps) {
      _mapController.move(point, 16);
    }
  }

  Future<void> _stopNavigation() async {
    await _positionSubscription?.cancel();
    _positionSubscription = null;

    await _tts.stop();

    if (mounted) {
      setState(() => _navigationActive = false);
    }

    _message('Navigation stopped.');
  }

  String _distanceText(double metres) => metres >= 1000
      ? '${(metres / 1000).toStringAsFixed(1)} km'
      : '${metres.round()} m';

  Widget _infoTile(String title, String value) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _brand.withOpacity(.09),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 12,
              color: Colors.black54,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final markers = <Marker>[
      if (_start != null)
        Marker(
          point: _start!,
          width: 42,
          height: 42,
          child: const Icon(
            Icons.trip_origin,
            color: Colors.green,
            size: 34,
          ),
        ),
      if (_destination != null)
        Marker(
          point: _destination!,
          width: 46,
          height: 46,
          child: const Icon(
            Icons.location_pin,
            color: Colors.red,
            size: 42,
          ),
        ),
      if (_current != null)
        Marker(
          point: _current!,
          width: 48,
          height: 48,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.blue.withOpacity(.16),
              shape: BoxShape.circle,
            ),
            child: const Center(
              child: Icon(
                Icons.navigation,
                color: Colors.blue,
                size: 30,
              ),
            ),
          ),
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'TruckRoute UAE',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: _brand,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'My location',
            onPressed: _busy ? null : _useCurrentLocation,
            icon: const Icon(Icons.my_location),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            flex: _navigationActive ? 6 : 5,
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter: _uaeCenter,
                    initialZoom: 7.2,
                    onTap: _onMapTap,
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.truckroute.uae',
                    ),
                    if (_routePoints.length > 1)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: _routePoints,
                            strokeWidth: 6,
                            color: Colors.blue,
                          ),
                        ],
                      ),
                    MarkerLayer(markers: markers),
                    const RichAttributionWidget(
                      attributions: [
                        TextSourceAttribution(
                          '© OpenStreetMap contributors',
                        ),
                      ],
                    ),
                  ],
                ),
                if (_navigationActive)
                  Positioned(
                    left: 12,
                    right: 12,
                    top: 12,
                    child: Card(
                      color: Colors.white,
                      elevation: 5,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.turn_right,
                              color: _brand,
                              size: 32,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _currentInstruction,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                  if (_steps.isNotEmpty)
                                    Text(
                                      'Next step ${_stepIndex + 1} of ${_steps.length}',
                                      style: const TextStyle(
                                        color: Colors.black54,
                                        fontSize: 12,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            flex: _navigationActive ? 4 : 5,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
              children: [
                if (_navigationActive) ...[
                  Row(
                    children: [
                      Expanded(
                        child: _infoTile(
                          'Distance',
                          _distanceText(_routeDistance),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _infoTile(
                          'Estimated time',
                          '${(_routeDuration / 60).round()} min',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.red,
                    ),
                    onPressed: _stopNavigation,
                    icon: const Icon(Icons.stop),
                    label: const Text('Stop Navigation'),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Keep map following GPS'),
                    value: _followGps,
                    onChanged: (v) =>
                        setState(() => _followGps = v),
                  ),
                ] else ...[
                  const Text(
                    'Plan your journey',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: _vehicle,
                    decoration: const InputDecoration(
                      labelText: 'Vehicle type',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      'Car',
                      'SUV / 4x4',
                      'Pickup',
                      'Light truck',
                      'Heavy truck',
                      '10/12-wheel truck',
                      'Trailer',
                      'Heavy bus',
                      'School bus',
                      'Passenger coach',
                    ].map((v) {
                      return DropdownMenuItem(
                        value: v,
                        child: Text(v),
                      );
                    }).toList(),
                    onChanged: (v) {
                      setState(() => _vehicle = v ?? 'Heavy truck');
                    },
                  ),
                  if (_isHeavy) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _weightController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Weight (tonnes)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _heightController,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Height (metres)',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 8),
                  TextField(
                    controller: _fromController,
                    decoration: InputDecoration(
                      labelText: 'Start location',
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(
                        Icons.trip_origin,
                        color: Colors.green,
                      ),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.search),
                        onPressed: _busy
                            ? null
                            : () => _searchPlace(
                                  _fromController.text,
                                  true,
                                ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _toController,
                    decoration: InputDecoration(
                      labelText: 'Destination in UAE',
                      border: const OutlineInputBorder(),
                      prefixIcon: const Icon(
                        Icons.location_pin,
                        color: Colors.red,
                      ),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.search),
                        onPressed: _busy
                            ? null
                            : () => _searchPlace(
                                  _toController.text,
                                  false,
                                ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _useCurrentLocation,
                        icon: const Icon(Icons.my_location),
                        label: const Text('Use GPS'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          setState(() => _selectStartOnMap = true);
                          _message('Tap map to select start.');
                        },
                        icon: const Icon(Icons.flag),
                        label: const Text('Pick start'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          setState(() => _selectStartOnMap = false);
                          _message('Tap map to select destination.');
                        },
                        icon: const Icon(Icons.place),
                        label: const Text('Pick destination'),
                      ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Voice navigation'),
                    value: _voiceNavigation,
                    onChanged: (v) =>
                        setState(() => _voiceNavigation = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Speed reminder'),
                    value: _speedAlerts,
                    onChanged: (v) =>
                        setState(() => _speedAlerts = v),
                  ),
                  if (_busy) const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: _brand,
                      minimumSize: const Size.fromHeight(50),
                    ),
                    onPressed: _busy ? null : _buildRoute,
                    icon: const Icon(Icons.alt_route),
                    label: const Text('Find Route'),
                  ),
                  if (_routePoints.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _infoTile(
                      'Route',
                      '${_distanceText(_routeDistance)}  •  '
                          '${(_routeDuration / 60).round()} min estimated',
                    ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.green,
                        minimumSize: const Size.fromHeight(50),
                      ),
                      onPressed: _startNavigation,
                      icon: const Icon(Icons.navigation),
                      label: const Text(
                        'Start Navigation in TruckRoute',
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.orange.withOpacity(.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'IMPORTANT: This version uses a public car-routing '
                      'service. It does NOT calculate legal heavy-truck '
                      'or bus routes, UAE height/weight restrictions, live '
                      'traffic, verified speed cameras or police radar. '
                      'Route guidance is experimental. Follow road signs '
                      'and official rules. Do not rely on this app alone '
                      'for commercial vehicle routing.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
