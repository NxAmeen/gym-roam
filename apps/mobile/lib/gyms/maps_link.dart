import 'gym_service.dart';

/// A standard Google Maps search for the gym. The phone opens it in the Maps
/// app if one is installed, otherwise in the browser. It needs no key, and
/// gyms have no coordinates yet, so it searches by name and address.
Uri gymMapsLink(Gym gym) => Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': '${gym.name}, ${gym.address}, ${gym.emirate}',
    });
