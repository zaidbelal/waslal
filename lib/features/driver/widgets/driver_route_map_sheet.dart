import 'package:wissal/core/utils/ledger_money.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import 'package:wissal/core/constants/app_adaptive_colors.dart';
import 'package:wissal/core/constants/app_colors.dart';
import 'driver_actions_helper.dart';

/// خريطة مسار التوصيل المجمّعة للسائق — تعرض جميع الطلبات النشطة مرتبة حسب الأقرب
class DriverRouteMapSheet extends StatefulWidget {
  final List<Map<String, dynamic>> orders;
  final void Function(String orderId, Map<String, dynamic> data) onOpenOrder;

  const DriverRouteMapSheet({
    super.key,
    required this.orders,
    required this.onOpenOrder,
  });

  static Future<void> show(
    BuildContext context, {
    required List<Map<String, dynamic>> orders,
    required void Function(String orderId, Map<String, dynamic> data)
        onOpenOrder,
  }) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DriverRouteMapSheet(
        orders: orders,
        onOpenOrder: onOpenOrder,
      ),
    );
  }

  @override
  State<DriverRouteMapSheet> createState() => _DriverRouteMapSheetState();
}

class _DriverRouteMapSheetState extends State<DriverRouteMapSheet> {
  final Completer<gmaps.GoogleMapController> _mapCtrl = Completer();
  gmaps.LatLng? _driverPos;
  bool _locating = false;
  String? _first;
  bool _plan = true;

  @override
  void initState() {
    super.initState();
    _tryFetchDriverPos();
  }

  Future<void> _tryFetchDriverPos() async {
    setState(() => _locating = true);
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.always ||
          perm == LocationPermission.whileInUse) {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 6),
          ),
        );
        if (mounted) {
          setState(
              () => _driverPos = gmaps.LatLng(pos.latitude, pos.longitude));
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  double _haversineKm(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLng = (lng2 - lng1) * math.pi / 180.0;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180.0) *
            math.cos(lat2 * math.pi / 180.0) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    final safe = a.clamp(0.0, 1.0);
    return r * 2 * math.atan2(math.sqrt(safe), math.sqrt(1 - safe));
  }

  List<_RouteStop> _buildSortedStops() {
    final remaining = <_RouteStop>[],
        missing = <_RouteStop>[],
        ordered = <_RouteStop>[];
    for (final o in widget.orders) {
      final x = double.tryParse(o['latitude'].toString()),
          y = double.tryParse(o['longitude'].toString());
      if (x == null ||
          y == null ||
          !x.isFinite ||
          !y.isFinite ||
          x.abs() > 90 ||
          y.abs() > 180 ||
          (x == 0 && y == 0)) {
        missing.add(_RouteStop(order: o));
        continue;
      }
      remaining.add(_RouteStop(order: o, lat: x, lng: y));
    }
    var last = _driverPos;
    while (remaining.isNotEmpty) {
      int choice = 0;
      double distance = double.infinity;
      for (int i = 0; i < remaining.length; i++) {
        final current = remaining[i];
        final km = last == null
            ? double.infinity
            : _haversineKm(
                last.latitude, last.longitude, current.lat!, current.lng!);
        if (ordered.isEmpty &&
            _first != null &&
            current.order['id'] == _first) {
          choice = i;
          distance = km;
          break;
        }
        if (!_plan) {
          distance = km;
          break;
        }
        if (km < distance) {
          choice = i;
          distance = km;
        }
      }
      final next = remaining.removeAt(choice);
      ordered.add(_RouteStop(
          order: next.order,
          lat: next.lat,
          lng: next.lng,
          distanceKm: distance.isFinite ? distance : null));
      last = gmaps.LatLng(next.lat!, next.lng!);
    }
    return [...ordered, ...missing];
  }

  @override
  Widget build(BuildContext context) {
    final stops = _buildSortedStops();
    final withCoords =
        stops.where((s) => s.lat != null && s.lng != null).toList();
    final points = [
      if (_driverPos != null) _driverPos!,
      for (final s in withCoords) gmaps.LatLng(s.lat!, s.lng!)
    ];
    final km = withCoords.fold<double>(0, (v, e) => v + (e.distanceKm ?? 0));
    final initialTarget = _driverPos ??
        (withCoords.isNotEmpty
            ? gmaps.LatLng(withCoords.first.lat!, withCoords.first.lng!)
            : const gmaps.LatLng(15.3694, 44.1910));

    final markers = <gmaps.Marker>{
      for (int i = 0; i < withCoords.length; i++)
        gmaps.Marker(
          markerId: gmaps.MarkerId(
              withCoords[i].order['id']?.toString() ?? 'stop_$i'),
          position: gmaps.LatLng(withCoords[i].lat!, withCoords[i].lng!),
          infoWindow: gmaps.InfoWindow(
            title:
                '${i + 1}. ${withCoords[i].order['store_name'] ?? withCoords[i].order['merchant_name'] ?? 'عميل'}',
            snippet: withCoords[i].distanceKm != null
                ? '${withCoords[i].distanceKm!.toStringAsFixed(1)} كم'
                : (withCoords[i].order['delivery_address']?.toString() ?? ''),
          ),
        ),
    };

    return Container(
      height: MediaQuery.of(context).size.height * 0.9,
      decoration: BoxDecoration(
        color: context.bgCard,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 42,
            height: 4,
            decoration: BoxDecoration(
              color: context.borderColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
            child: Row(
              children: [
                const Icon(Icons.route_rounded, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'جولة التوصيل · ${stops.length}',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: context.textPrimary,
                        ),
                      ),
                      Text(
                        _locating
                            ? 'جارٍ تحديد نقطة البداية…'
                            : _driverPos == null
                                ? 'البداية من أول محطة. اختر الدبوس لتغييرها.'
                                : 'المسافات تقريبية بخط مستقيم بين المحطات',
                        style: TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 11,
                          color: context.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close_rounded, color: context.textPrimary),
                ),
              ],
            ),
          ),
          SizedBox(
            height: MediaQuery.of(context).size.height * 0.29,
            child: gmaps.GoogleMap(
              initialCameraPosition: gmaps.CameraPosition(
                target: initialTarget,
                zoom: 13.5,
              ),
              myLocationEnabled: _driverPos != null,
              myLocationButtonEnabled: _driverPos != null,
              markers: markers,
              polylines: {
                if (points.length >= 2)
                  gmaps.Polyline(
                      polylineId: const gmaps.PolylineId('suggestion'),
                      points: points,
                      width: 4,
                      color: const Color(0xff0b795d),
                      patterns: [
                        gmaps.PatternItem.dash(14),
                        gmaps.PatternItem.gap(8)
                      ])
              },
              onMapCreated: (c) {
                if (!_mapCtrl.isCompleted) _mapCtrl.complete(c);
              },
            ),
          ),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(children: [
                          for (final optimize in [true, false])
                            Padding(
                                padding:
                                    const EdgeInsetsDirectional.only(end: 6),
                                child: ChoiceChip(
                                    label: Text(optimize
                                        ? 'الأقرب تاليًا'
                                        : 'ترتيب القائمة'),
                                    selected: _plan == optimize,
                                    onSelected: (_) => setState(() {
                                          _plan = optimize;
                                          _first = null;
                                        }))),
                          IconButton(
                              tooltip: 'تحديث موقعي',
                              onPressed: _locating ? null : _tryFetchDriverPos,
                              icon: const Icon(Icons.my_location_rounded)),
                          if (_first != null)
                            TextButton(
                                onPressed: () => setState(() => _first = null),
                                child: const Text('إلغاء التثبيت'))
                        ])),
                    Text(
                        'المواقع ${withCoords.length}/${stops.length}  •  مسافة مباشرة ${km.toStringAsFixed(1)} كم',
                        style: TextStyle(
                            fontSize: 12, color: context.textSecondary))
                  ])),
          Expanded(
            child: ListView.separated(
              padding: EdgeInsets.fromLTRB(
                  16, 4, 16, 16 + MediaQuery.of(context).padding.bottom),
              itemCount: stops.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final stop = stops[index];
                final order = stop.order;
                final orderId = order['id']?.toString() ?? '';
                final name = order['store_name'] ??
                    order['merchant_name'] ??
                    order['customer_name'] ??
                    'عميل';
                final addr = order['delivery_address']?.toString() ?? '';
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: context.bgInput,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: context.borderColor),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 15,
                        backgroundColor: AppColors.primary,
                        child: Text(
                          '${index + 1}',
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: GestureDetector(
                          onTap: () {
                            Navigator.pop(context);
                            widget.onOpenOrder(orderId, order);
                          },
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name.toString(),
                                style: TextStyle(
                                  fontFamily: 'Cairo',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: context.textPrimary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (addr.isNotEmpty)
                                Text(addr,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: context.textSecondary)),
                              Text(
                                  stop.lat == null
                                      ? 'دون إحداثيات'
                                      : stop.distanceKm == null
                                          ? 'نقطة البداية'
                                          : '${stop.distanceKm!.toStringAsFixed(1)} كم من ${index == 0 ? "موقعك" : "السابقة"}',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: context.textSecondary)),
                              Text(
                                  (order['payment_method'] ?? 'cash') == 'cash'
                                      ? 'تحصيل ${ledgerMoney((order['total_amount'] ?? order['total']) as num? ?? 0)} ر.ي'
                                      : 'دفع آجل',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      ),
                      if (stop.lat != null && orderId.isNotEmpty)
                        IconButton(
                            tooltip: 'تثبيت أول محطة',
                            onPressed: () => setState(() {
                                  _first = _first == orderId ? null : orderId;
                                  _plan = true;
                                }),
                            icon: Icon(
                                _first == orderId
                                    ? Icons.push_pin
                                    : Icons.push_pin_outlined,
                                size: 19)),
                      IconButton(
                        tooltip: 'ملاحة GPS',
                        onPressed: () async {
                          if (stop.lat != null &&
                              stop.lng != null &&
                              _mapCtrl.isCompleted) {
                            final ctrl = await _mapCtrl.future;
                            ctrl.animateCamera(
                              gmaps.CameraUpdate.newLatLngZoom(
                                gmaps.LatLng(stop.lat!, stop.lng!),
                                16,
                              ),
                            );
                          }
                          if (context.mounted) {
                            await DriverActionsHelper.launchGpsNavigation(
                              context,
                              lat: stop.lat,
                              lng: stop.lng,
                              address: addr,
                            );
                          }
                        },
                        icon: const Icon(Icons.navigation_rounded,
                            color: AppColors.primary),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _RouteStop {
  final Map<String, dynamic> order;
  final double? lat;
  final double? lng;
  final double? distanceKm;

  const _RouteStop({
    required this.order,
    this.lat,
    this.lng,
    this.distanceKm,
  });
}
