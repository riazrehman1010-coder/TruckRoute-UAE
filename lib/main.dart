
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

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
  final _speedLimitController = TextEditingController(text: '120');

  static const LatLng _uaeCenter = LatLng(25.2048, 55.2708);

  String _vehicle = 'Car';
  bool _selectStartOnMap = false;
  bool _busy = false;
  bool _speedAlerts = true;
  bool _speedTracking = false;
  bool _speedWarningShown = false;

  LatLng? _start;
  LatLng? _destination;
  LatLng? _currentLocation;

  double _speedKmh = 0;
  double? _routeDistanceKm;
  double? _routeDurationMin;

  List<LatLng> _routePoints = [];
  List<Map<String, dynamic>> _favorites = [];

  StreamSubscription<Position>? _positionSubscription;

  @override
  void initState() {
    super.initState();
    _loadFavorites();
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _mapController.dispose();
    _fromController.dispose();
    _toController.dispose();
    _weightController.dispose();
    _heightController.dispose();
    _speedLimitController.dispose();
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

  Future<bool> _checkLocationPermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      _message('Please turn on GPS.');
      return false;
    }

    var permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      _message('Please allow location permission in App settings.');
      return false;
    }

    return true;
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _busy = true);

    try {
      if (!await _checkLocationPermission()) return;

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      final point = LatLng(position.latitude, position.longitude);

      if (!mounted) return;

      setState(() => _currentLocation = point);
      _setPoint(point, true);
      _message('Current GPS location selected.');
    } catch (e) {
      _message('GPS error. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _searchPlace(String query, bool isStart) async {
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
        headers: const {'User-Agent': 'TruckRouteUAE/3.0'},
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
      final coordinates = route['geometry']['coordinates'] as List;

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

      if (points.isNotEmpty) {
        _mapController.fitCamera(
          CameraFit.coordinates(
            coordinates: points,
            padding: const EdgeInsets.all(45),
          ),
        );
      }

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

  // GPS speed monitoring
  Future<void> _toggleSpeedTracking() async {
    if (_speedTracking) {
      await _positionSubscription?.cancel();
      _positionSubscription = null;

      setState(() {
        _speedTracking = false;
        _speedKmh = 0;
        _speedWarningShown = false;
      });

      _message('Speed monitoring stopped.');
      return;
    }

    if (!await _checkLocationPermission()) return;

    try {
      _positionSubscription =
          Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 5,
        ),
      ).listen((position) {
        final speed = position.speed * 3.6;
        final limit =
            double.tryParse(_speedLimitController.text) ?? 120;

        if (!mounted) return;

        setState(() {
          _speedKmh = speed < 0 ? 0 : speed;
          _currentLocation = LatLng(
            position.latitude,
            position.longitude,
          );
        });

        if (_speedAlerts && _speedKmh > limit) {
          if (!_speedWarningShown) {
            _speedWarningShown = true;
            SystemSound.play(SystemSoundType.alert);
            _message('Warning! Your speed is above your set limit.');
          }
        } else {
          _speedWarningShown = false;
        }
      });

      setState(() => _speedTracking = true);
      _message('GPS speed monitoring started.');
    } catch (e) {
      _message('Could not start speed monitoring.');
    }
  }

  // Favourite places
  Future<void> _loadFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('truckroute_favorites');

    if (saved == null) return;

    try {
      final list = jsonDecode(saved) as List;
      if (!mounted) return;

      setState(() {
        _favorites = list
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
      });
    } catch (e) {
      _message('Could not load saved places.');
    }
  }

  Future<void> _saveFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'truckroute_favorites',
      jsonEncode(_favorites),
    );
  }

  Future<void> _saveFavorite() async {
    final point = _destination ?? _start;

    if (point == null) {
      _message('Select a place on the map first.');
      return;
    }

    final controller = TextEditingController();

    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save favourite place'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Place name',
            hintText: 'Example: Home or Work',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              context,
              controller.text.trim(),
            ),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    controller.dispose();

    if (name == null || name.isEmpty) return;

    setState(() {
      _favorites.add({
        'name': name,
        'lat': point.latitude,
        'lon': point.longitude,
      });
    });

    await _saveFavorites();
    _message('Favourite place saved.');
  }

  Future<void> _deleteFavorite(int index) async {
    setState(() => _favorites.removeAt(index));
    await _saveFavorites();
  }

  void _selectFavorite(Map<String, dynamic> item) {
    final point = LatLng(
      (item['lat'] as num).toDouble(),
      (item['lon'] as num).toDouble(),
    );

    _setPoint(point, false);
    _message('Favourite selected as destination.');
  }

  // Share live/current location
  Future<void> _shareLocation() async {
    LatLng? point = _currentLocation ?? _start;

    if (point == null) {
      await _useCurrentLocation();
      point = _currentLocation ?? _start;
    }

    if (point == null) {
      _message('Location is not available.');
      return;
    }

    final link =
        'https://www.google.com/maps/search/?api=1&query='
        '${point.latitude},${point.longitude}';

    await Share.share(
      'My location:\n$link',
      subject: 'My location - TruckRoute UAE',
    );
  }

  // Open Google Maps for voice navigation
  Future<void> _openNavigation() async {
    if (_destination == null) {
      _message('Select a destination first.');
      return;
    }

    final destination =
        '${_destination!.latitude},${_destination!.longitude}';

    final origin = _start == null
        ? ''
        : '&origin=${_start!.latitude},${_start!.longitude}';

    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
      '$origin&destination=$destination&travelmode=driving',
    );

    if (!await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    )) {
      _message('Could not open Google Maps.');
    }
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
      if (_currentLocation != null)
        Marker(
          point: _currentLocation!,
          width: 35,
          height: 35,
          child: const Icon(
            Icons.my_location,
            color: Colors.blue,
            size: 28,
          ),
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('TruckRoute UAE'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Share location',
            onPressed: _shareLocation,
            icon: const Icon(Icons.share_location),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            flex: 5,
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _uaeCenter,
                initialZoom: 7.5,
                onTap: _onMapTap,
              ),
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
            flex: 6,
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
                      onPressed: _busy ? null : _useCurrentLocation,
                      icon: const Icon(Icons.my_location),
                      label: const Text('Use my GPS'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        setState(() => _selectStartOnMap = true);
                        _message('Tap map to select starting point.');
                      },
                      icon: const Icon(Icons.trip_origin),
                      label: const Text('Pick start'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        setState(() => _selectStartOnMap = false);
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
                        crossAxisAlignment: CrossAxisAlignment.start,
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
                            'Estimated time: '
                            '${(_routeDurationMin! / 60).floor()} hours '
                            '${(_routeDurationMin! % 60).round()} minutes',
                          ),
                          Text('Vehicle: $_vehicle'),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                            onPressed: _openNavigation,
                            icon: const Icon(Icons.navigation),
                            label: const Text('Navigate with Google Maps'),
                          ),
                        ],
                      ),
                    ),
                  ),

                const Divider(height: 25),

                const Text(
                  'GPS Speed Monitor',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Text(
                          '${_speedKmh.toStringAsFixed(1)} km/h',
                          style: const TextStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        TextField(
                          controller: _speedLimitController,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Your speed alert limit (km/h)',
                          ),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Speed alerts'),
                          value: _speedAlerts,
                          onChanged: (v) {
                            setState(() {
                              _speedAlerts = v;
                              _speedWarningShown = false;
                            });
                          },
                        ),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _toggleSpeedTracking,
                            icon: Icon(
                              _speedTracking
                                  ? Icons.stop
                                  : Icons.speed,
                            ),
                            label: Text(
                              _speedTracking
                                  ? 'Stop speed monitoring'
                                  : 'Start speed monitoring',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const Divider(height: 25),

                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Favourite Places',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _saveFavorite,
                      icon: const Icon(Icons.bookmark_add),
                      label: const Text('Save place'),
                    ),
                  ],
                ),

                if (_favorites.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('No favourite places saved yet.'),
                  ),

                ..._favorites.asMap().entries.map((entry) {
                  final index = entry.key;
                  final item = entry.value;

                  return Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.favorite,
                        color: Colors.red,
                      ),
                      title: Text(item['name'].toString()),
                      subtitle: Text(
                        '${item['lat']}, ${item['lon']}',
                      ),
                      onTap: () => _selectFavorite(item),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _deleteFavorite(index),
                      ),
                    ),
                  );
                }),

                const SizedBox(height: 10),

                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _shareLocation,
                    icon: const Icon(Icons.share_location),
                    label: const Text('Share my current location'),
                  ),
                ),

                const SizedBox(height: 12),

                const Text(
                  'Important: OSRM gives a general driving route. '
                  'It does not verify UAE truck restrictions, bridge '
                  'heights, vehicle weights or legal access. '
                  'Speed alerts use your manually entered limit; '
                  'they do not automatically detect official road '
                  'speed limits. GPS speed may not be exact. '
                  'Always follow official road signs and authorities.',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.black54,
                  ),
                ),

                if (_busy) const LinearProgressIndicator(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
