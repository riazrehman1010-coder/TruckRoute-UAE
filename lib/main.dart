
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

void main() => runApp(const TruckRouteApp());

class TruckRouteApp extends StatelessWidget {
  const TruckRouteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'TruckRoute UAE',
      theme: ThemeData(
        colorSchemeSeed: Colors.teal,
        useMaterial3: true,
      ),
      home: const MapHomePage(),
    );
  }
}

class MapHomePage extends StatefulWidget {
  const MapHomePage({super.key});

  @override
  State<MapHomePage> createState() => _MapHomePageState();
}

class _MapHomePageState extends State<MapHomePage> {
  final MapController _mapController = MapController();

  final _fromController = TextEditingController();
  final _toController = TextEditingController();
  final _weightController = TextEditingController();
  final _heightController = TextEditingController();

  static const LatLng _uaeCenter = LatLng(25.2048, 55.2708);

  String _vehicle = 'Car';
  bool _speedAlerts = true;
  bool _voiceNavigation = true;
  bool _selectStartOnMap = false;
  bool _busy = false;

  LatLng? _start;
  LatLng? _destination;

  List<LatLng> _routePoints = [];
  double? _routeDistanceKm;
  double? _routeDurationMin;

  @override
  void dispose() {
    _fromController.dispose();
    _toController.dispose();
    _weightController.dispose();
    _heightController.dispose();
    super.dispose();
  }

  void _message(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String _coordinateText(LatLng point) =>
      '${point.latitude.toStringAsFixed(5)}, '
      '${point.longitude.toStringAsFixed(5)}';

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
      _routeDistanceKm = null;
      _routeDurationMin = null;
    });

    _mapController.move(point, 13);
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _busy = true);

    try {
      final enabled =
          await Geolocator.isLocationServiceEnabled();

      if (!enabled) {
        _message('Please turn on GPS.');
        return;
      }

      var permission = await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _message('Please allow location permission in App settings.');
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      final point = LatLng(
        position.latitude,
        position.longitude,
      );

      if (!mounted) return;

      _setPoint(point, true);
      _message('Current GPS location selected.');
    } catch (e) {
      _message('GPS error. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _searchPlace(
    String query,
    bool isStart,
  ) async {
    if (query.trim().isEmpty) {
      _message('Enter a place or coordinates.');
      return;
    }

    final parts = query.split(',');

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
          'q': query,
          'format': 'jsonv2',
          'limit': '1',
          'countrycodes': 'ae',
        },
      );

      final response = await http.get(
        uri,
        headers: const {
          'User-Agent': 'TruckRouteUAE/2.1',
        },
      );

      if (response.statusCode != 200) {
        _message('Search unavailable. Try again.');
        return;
      }

      final results = jsonDecode(response.body) as List;

      if (results.isEmpty) {
        _message('Place not found in UAE.');
        return;
      }

      final result = results.first;

      final point = LatLng(
        double.parse(result['lat'].toString()),
        double.parse(result['lon'].toString()),
      );

      _setPoint(point, isStart);
    } catch (e) {
      _message('Search failed. Check internet.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _getRoute() async {
    if (_start == null || _destination == null) {
      _message('Select starting point and destination first.');
      return;
    }

    setState(() => _busy = true);

    try {
      final uri = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${_start!.longitude},${_start!.latitude};'
        '${_destination!.longitude},${_destination!.latitude}'
        '?overview=full&geometries=geojson',
      );

      final response = await http.get(uri);

      if (response.statusCode != 200) {
        _message('Route service unavailable.');
        return;
      }

      final data = jsonDecode(response.body);
      final routes = data['routes'] as List;

      if (routes.isEmpty) {
        _message('No route found.');
        return;
      }

      final route = routes.first;
      final coordinates =
          route['geometry']['coordinates'] as List;

      final points = coordinates.map<LatLng>((p) {
        return LatLng(
          (p[1] as num).toDouble(),
          (p[0] as num).toDouble(),
        );
      }).toList();

      if (!mounted) return;

      setState(() {
        _routePoints = points;
        _routeDistanceKm =
            (route['distance'] as num).toDouble() / 1000;
        _routeDurationMin =
            (route['duration'] as num).toDouble() / 60;
      });

      _mapController.fitCamera(
        CameraFit.coordinates(
          coordinates: points,
          padding: const EdgeInsets.all(45),
        ),
      );

      _message('Route calculated successfully.');
    } catch (e) {
      _message('Could not calculate route. Check internet.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _onMapTap(TapPosition tapPosition, LatLng point) {
    _setPoint(point, _selectStartOnMap);

    _message(
      _selectStartOnMap
          ? 'Starting location selected.'
          : 'Destination selected.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final markers = <Marker>[
      if (_start != null)
        Marker(
          point: _start!,
          width: 48,
          height: 48,
          child: const Icon(
            Icons.trip_origin,
            color: Colors.green,
            size: 38,
          ),
        ),
      if (_destination != null)
        Marker(
          point: _destination!,
          width: 48,
          height: 48,
          child: const Icon(
            Icons.location_pin,
            color: Colors.red,
            size: 44,
          ),
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('TruckRoute UAE'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: Column(
        children: [
          Expanded(
            flex: 5,
            child: FlutterMap(
              mapController: _mapController,
              options: const MapOptions(
                initialCenter: _uaeCenter,
                initialZoom: 7.5,
              ).copyWith(onTap: _onMapTap),
              children: [
                TileLayer(
                  urlTemplate:
                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.truckroute.uae',
                ),

                if (_routePoints.isNotEmpty)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: _routePoints,
                        color: Colors.blue,
                        strokeWidth: 5,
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
          ),

          Expanded(
            flex: 5,
            child: ListView(
              padding: const EdgeInsets.all(14),
              children: [
                const Text(
                  'Choose your journey',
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
                    setState(() => _vehicle = v ?? 'Car');
                  },
                ),

                const SizedBox(height: 8),

                TextField(
                  controller: _weightController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Vehicle weight (tonnes)',
                    border: OutlineInputBorder(),
                  ),
                ),

                const SizedBox(height: 8),

                TextField(
                  controller: _heightController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Vehicle height (metres)',
                    border: OutlineInputBorder(),
                  ),
                ),

                const SizedBox(height: 8),

                TextField(
                  controller: _fromController,
                  decoration: InputDecoration(
                    labelText: 'Starting location',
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
                    labelText: 'Destination',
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

                const SizedBox(height: 10),

                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed:
                          _busy ? null : _useCurrentLocation,
                      icon: const Icon(Icons.my_location),
                      label: const Text('Use my GPS'),
                    ),

                    OutlinedButton.icon(
                      onPressed: () {
                        setState(
                          () => _selectStartOnMap = true,
                        );
                        _message('Tap map to select starting point.');
                      },
                      icon: const Icon(Icons.trip_origin),
                      label: const Text('Pick start'),
                    ),

                    OutlinedButton.icon(
                      onPressed: () {
                        setState(
                          () => _selectStartOnMap = false,
                        );
                        _message('Tap map to select destination.');
                      },
                      icon: const Icon(Icons.location_pin),
                      label: const Text('Pick destination'),
                    ),
                  ],
                ),

                const SizedBox(height: 12),

                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _getRoute,
                    icon: const Icon(Icons.route),
                    label: const Text('Calculate Route'),
                  ),
                ),

                if (_routeDistanceKm != null &&
                    _routeDurationMin != null)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment:
                            CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Route Information',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Distance: ${_routeDistanceKm!.toStringAsFixed(1)} km',
                          ),
                          Text(
                            'Estimated time: ${(_routeDurationMin! / 60).floor()} hours '
                            '${(_routeDurationMin! % 60).round()} minutes',
                          ),
                          Text('Vehicle: $_vehicle'),
                        ],
                      ),
                    ),
                  ),

                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Speed-limit alerts'),
                  value: _speedAlerts,
                  onChanged: (v) {
                    setState(() => _speedAlerts = v);
                  },
                ),

                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Voice navigation'),
                  value: _voiceNavigation,
                  onChanged: (v) {
                    setState(() => _voiceNavigation = v);
                  },
                ),

                if (_busy)
                  const LinearProgressIndicator(),

                const SizedBox(height: 8),

                const Text(
                  'OSRM provides a general driving route. '
                  'It does not verify UAE truck restrictions, '
                  'bridge heights, vehicle weights or legal access. '
                  'Check official road signs and authorities before travel.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.black54,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
