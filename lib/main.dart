import 'package:flutter/material.dart';
import 'package:arcgis_maps/arcgis_maps.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:io' show Platform;

// TODO:
// Add comments throughout the code for clarity
// Add error handling for network requests
// Add loading indicators while fetching data
// Improve UI/UX design
// Add additional features like filtering fires by status, date, etc.
// Add loading screen while map and data are loading
// Add home screen with app info
// Add icons and images to assets
// Confirm app works on iOS and Android devices
// Add legend for map symbols


void main() {
  // Your API key here - get one from https://developers.arcgis.com
  // $ flutter run --dart-define=API_KEY=<Your_Secret_Key>
  const apiKey = String.fromEnvironment('API_KEY', defaultValue: '');
  ArcGISEnvironment.apiKey = apiKey;
  
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    // If running on Windows, bypass ArcGIS Maps widget to avoid plugin errors
    if (Platform.isWindows) {
      return MaterialApp(
        home: Scaffold(
          appBar: AppBar(title: const Text('Unsupported Platform')),
          body: const Center(child: Text('ArcGIS Maps is not supported on Windows.')),
        ),
      );
    } 

    return MaterialApp(
      title: 'California Wildfire Tracker',
      theme: ThemeData(
        primarySwatch: Colors.red,
        useMaterial3: true,
      ),
      home: const WildfireMapScreen(),
    );
  }
}

class WildfireMapScreen extends StatefulWidget {
  const WildfireMapScreen({super.key});

  @override
  State<WildfireMapScreen> createState() => _WildfireMapScreenState();
}

class _WildfireMapScreenState extends State<WildfireMapScreen> {
  final _mapViewController = ArcGISMapView.createController();
  final _graphicsOverlay = GraphicsOverlay();
  final _perimeterOverlay = GraphicsOverlay();
  
  @override
  void initState() {
    super.initState();
    _initializeMap();
  }

  Future<void> _initializeMap() async {
    // Create base map
    final map = ArcGISMap.withBasemapStyle(BasemapStyle.arcGISTopographic);
    
    map.initialViewpoint = Viewpoint.withLatLongScale(
      latitude: 36.7783,
      longitude: -119.4179,
      scale: 10000000,
    );
    
    // Set the map on the controller
    _mapViewController.arcGISMap = map;
    
    // Add graphics overlays
    _mapViewController.graphicsOverlays.add(_perimeterOverlay);
    _mapViewController.graphicsOverlays.add(_graphicsOverlay);
    
    // Load fire data
    await _loadFireIncidents();
    await _loadFirePerimeters();
  }

  Future<void> _loadFireIncidents() async {
    try {
      final response = await http.get(
        Uri.parse('https://incidents.fire.ca.gov/umbraco/api/IncidentApi/GeoJsonList?inactive=false'),
      );
      
      if (response.statusCode == 200) {
        final geojson = json.decode(response.body);
        final features = geojson['features'] as List;
        
        for (final feature in features) {
          final coords = feature['geometry']['coordinates'];
          final props = feature['properties'];
          
          // Create point for fire location
          final point = ArcGISPoint(
            x: coords[0].toDouble(),
            y: coords[1].toDouble(),
            spatialReference: SpatialReference.wgs84,
          );
          
          // Create marker symbol
          final markerSymbol = SimpleMarkerSymbol(
            style: SimpleMarkerSymbolStyle.circle,
            color: props['IsActive'] == true ? Colors.red : Colors.orange,
            size: 12,
          );
          
          // Create graphic with attributes
          final graphic = Graphic(
            geometry: point,
            symbol: markerSymbol,
            attributes: {
              'Name': props['Name'] ?? 'Unknown',
              'Location': props['Location'] ?? 'Unknown',
              'AcresBurned': props['AcresBurned'] ?? 0,
              'Started': props['StartedDateOnly'] ?? 'Unknown',
              'Url': props['Url'] ?? '',
              'County': props['County'] ?? 'Unknown',
              'PercentContained': props['PercentContained'] ?? 0,
              'IsActive': props['IsActive'] ?? false,
            },
          );
          
          _graphicsOverlay.graphics.add(graphic);
          
          // Add text symbol for fire name
          final textSymbol = TextSymbol(
            text: props['Name'] ?? '',
            color: Colors.black,
            size: 10,
            horizontalAlignment: HorizontalAlignment.left,
            verticalAlignment: VerticalAlignment.middle,
            // offsetX: 15,
          );
          
          final textGraphic = Graphic(
            geometry: point,
            symbol: textSymbol,
          );
          
          _graphicsOverlay.graphics.add(textGraphic);
        }
      }
    } catch (e) {
      print('Error loading fire incidents: $e');
    }
  }

  Future<void> _loadFirePerimeters() async {
    try {
      final response = await http.get(
        Uri.parse('https://gis.data.cnra.ca.gov/api/download/v1/items/025fb2ea05f14890b2b11573341b5b18/geojson?layers=0'),
      );
      
      if (response.statusCode == 200) {
        final geojson = json.decode(response.body);
        final features = geojson['features'] as List;
        
        for (final feature in features) {
          final props = feature['properties'];
          
          // Filter for active fires only
          if (props['displayStatus'] != 'active') continue;
          
          final geometry = feature['geometry'];
          if (geometry['type'] != 'Polygon') continue;
          
          final coordinates = geometry['coordinates'][0] as List;
          final points = <ArcGISPoint>[];
          
          for (final coord in coordinates) {
            points.add(ArcGISPoint(
              x: coord[0].toDouble(),
              y: coord[1].toDouble(),
              spatialReference: SpatialReference.wgs84,
            ));
          }
          
          // Create polygon
          final polygonBuilder = PolygonBuilder(spatialReference: SpatialReference.wgs84);
          for (final point in points) {
            polygonBuilder.addPoint(point);
          }
          final polygon = polygonBuilder.toGeometry();
          
          // Create fill symbol for perimeter
          final fillSymbol = SimpleFillSymbol(
            style: SimpleFillSymbolStyle.solid,
            color: Colors.red.withOpacity(0.3),
            outline: SimpleLineSymbol(
              style: SimpleLineSymbolStyle.solid,
              color: Colors.red,
              width: 2,
            ),
          );
          
          final graphic = Graphic(
            geometry: polygon,
            symbol: fillSymbol,
            attributes: {
              'incident_name': props['incident_name'] ?? '',
              'area_acres': props['area_acres'] ?? 0,
              'type': props['type'] ?? '',
            },
          );
          
          _perimeterOverlay.graphics.add(graphic);
          
          // Add label for perimeter if name exists
          final incidentName = props['incident_name'];
          if (incidentName != null && incidentName.toString().isNotEmpty) {
            // Calculate center of polygon for label placement
            final extent = polygon.extent;
            final centerPoint = ArcGISPoint(
              x: extent.center.x,
              y: extent.center.y,
              spatialReference: SpatialReference.wgs84,
            );
            
            final textSymbol = TextSymbol(
              text: incidentName.toString(),
              color: Colors.black,
              size: 12,
              // fontWeight: FontWeight.bold,
              // backgroundColor: Colors.white.withOpacity(0.7),
              horizontalAlignment: HorizontalAlignment.center,
              verticalAlignment: VerticalAlignment.middle,
            );
            
            final textGraphic = Graphic(
              geometry: centerPoint,
              symbol: textSymbol,
            );
            
            _perimeterOverlay.graphics.add(textGraphic);
                    }
        }
      }
    } catch (e) {
      print('Error loading fire perimeters: $e');
    }
  }

  void _onTap(Offset localPosition) async {
    // Identify graphics at tap location
    final result = await _mapViewController.identifyGraphicsOverlay(
      _graphicsOverlay,
      screenPoint: localPosition,
      tolerance: 10,
      maximumResults: 1,
    );
    
    if (result.graphics.isNotEmpty) {
      final graphic = result.graphics.first;
      final attributes = graphic.attributes;
      
      if (attributes.isNotEmpty && attributes['Name'] != null) {
        if (!mounted) return;
        
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(attributes['Name'] ?? 'Fire Information'),
            content: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildInfoRow('Location', attributes['Location']),
                  _buildInfoRow('County', attributes['County']),
                  _buildInfoRow('Acres Burned', '${attributes['AcresBurned']}'),
                  _buildInfoRow('Containment', '${attributes['PercentContained']}%'),
                  _buildInfoRow('Start Date', attributes['Started']),
                  _buildInfoRow('Status', attributes['IsActive'] == true ? 'Active' : 'Inactive'),
                  const SizedBox(height: 10),
                  if (attributes['Url'] != null && attributes['Url'].toString().isNotEmpty)
                    Text(
                      'URL: ${attributes['Url']}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.blue,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      }
    }
  }

  Widget _buildInfoRow(String label, dynamic value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label: ',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          Expanded(
            child: Text(value?.toString() ?? 'Unknown'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('California Wildfire Tracker'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: ArcGISMapView(
        controllerProvider: () => _mapViewController,
        onTap: _onTap,
      ),
    );
  }

  @override
  void dispose() {
    _mapViewController.dispose();
    super.dispose();
  }
}