import 'package:flutter/widgets.dart';

/// App-wide route observer. Screens holding hardware resources (the camera) subscribe with
/// [RouteAware] to release them while another route covers them.
final RouteObserver<ModalRoute<void>> routeObserver = RouteObserver<ModalRoute<void>>();
