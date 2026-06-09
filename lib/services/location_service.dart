import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:geocoding/geocoding.dart'; // This provides placemarkFromCoordinates

class LocationService {
  static Future<bool> requestLocationPermission() async {
    try {
      final status = await Permission.location.request();
      final isGranted = status.isGranted;
      
      if (isGranted) {
        print('✅ Location permission granted');
      } else {
        print('❌ Location permission denied');
      }
      
      return isGranted;
    } catch (e) {
      print('❌ Error requesting location permission: $e');
      return false;
    }
  }

  static Future<Position?> getCurrentLocation() async {
    try {
      // Check if location services are enabled
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        print('❌ Location services are disabled');
        return null;
      }

      // Check permissions
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          print('❌ Location permissions denied');
          return null;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        print('❌ Location permissions permanently denied');
        return null;
      }

      // Get current position with high accuracy
      Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 10),
      );

      print('📍 Got location: ${position.latitude}, ${position.longitude}');
      return position;
    } catch (e) {
      print('❌ Error getting location: $e');
      return null;
    }
  }

  static Future<String> getAddressFromLatLng(Position position) async {
    try {
      // Use the TOP-LEVEL function from geocoding package (NOT Geolocator.placemarkFromCoordinates)
      List<Placemark> placemarks = await placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );

      if (placemarks.isNotEmpty) {
        Placemark place = placemarks.first;
        
        // Build a readable address
        List<String> addressParts = [];
        
        if (place.subThoroughfare != null && place.subThoroughfare!.isNotEmpty) 
          addressParts.add(place.subThoroughfare!);
        if (place.thoroughfare != null && place.thoroughfare!.isNotEmpty) 
          addressParts.add(place.thoroughfare!);
        if (place.subLocality != null && place.subLocality!.isNotEmpty) 
          addressParts.add(place.subLocality!);
        if (place.locality != null && place.locality!.isNotEmpty) 
          addressParts.add(place.locality!);
        if (place.administrativeArea != null && place.administrativeArea!.isNotEmpty) 
          addressParts.add(place.administrativeArea!);
        if (place.postalCode != null && place.postalCode!.isNotEmpty) 
          addressParts.add(place.postalCode!);
        if (place.country != null && place.country!.isNotEmpty) 
          addressParts.add(place.country!);
        
        String address = addressParts.join(', ');
        print('📍 Address: $address');
        return address;
      }
      return 'Address not available';
    } catch (e) {
      print('❌ Error getting address: $e');
      return 'Address not available';
    }
  }

  static String getGoogleMapsUrl(double latitude, double longitude) {
    return 'https://www.google.com/maps/search/?api=1&query=$latitude,$longitude';
  }

  static String getAppleMapsUrl(double latitude, double longitude) {
    return 'https://maps.apple.com/?q=$latitude,$longitude';
  }
  
  static String getWazeUrl(double latitude, double longitude) {
    return 'https://waze.com/ul?ll=$latitude,$longitude&navigate=yes';
  }
}