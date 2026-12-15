import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../data/models/user_address.dart';
import 'location_view_model.dart';

class LocationSheet extends ConsumerStatefulWidget {
  /// Open with the "add address" form already showing (booking flow).
  final bool startAdding;

  const LocationSheet({super.key, this.startAdding = false});

  static Future<void> show(BuildContext context, {bool startAdding = false}) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => LocationSheet(startAdding: startAdding),
    );
  }

  @override
  ConsumerState<LocationSheet> createState() => _LocationSheetState();
}

/// Why a typed visit address can't be saved yet (null = complete). The
/// house / flat, city and a 6-digit pincode are required; "Street & landmark"
/// and "Locality" are optional (same rule as the website).
String? addressFormProblem({
  required String houseNo,
  String street = '',
  String locality = '',
  required String city,
  required String pincode,
}) {
  if (houseNo.trim().isEmpty) return 'Please enter the flat / house number and building';
  if (city.trim().isEmpty) return 'Please enter the city';
  if (!RegExp(r'^[1-9]\d{5}$').hasMatch(pincode.trim())) return 'Please enter a valid 6-digit pincode';
  return null;
}

InputDecoration _fieldDecoration(String label, String hint) => InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
      ),
    );

class _LocationSheetState extends ConsumerState<LocationSheet> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _isAddingNew = false;

  // Add new address form controllers
  final _houseNoController = TextEditingController();
  final _landmarkController = TextEditingController();
  final _localityController = TextEditingController();
  final _cityController = TextEditingController();
  final _pincodeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _isAddingNew = widget.startAdding;
    _prefillFromGps();
  }

  /// Where the GPS prefill came from: saved with the new address.
  double? _gpsLat;
  double? _gpsLng;

  /// A new address starts from the phone's location (like other apps): street
  /// & landmark, locality, city and pincode come from GPS, all editable; the
  /// house / flat is left for the customer.
  void _prefillFromGps() {
    final gps = ref.read(locationViewModelProvider).savedAddresses.where((a) => a.id == 'gps').firstOrNull;
    if (gps == null) return;
    void fill(TextEditingController c, String v) {
      if (c.text.trim().isEmpty && v.trim().isNotEmpty) c.text = v.trim();
    }
    fill(_landmarkController, gps.landmark);
    if (!RegExp(r'^-?\d').hasMatch(gps.locality)) fill(_localityController, gps.locality.split(',').first);
    fill(_cityController, gps.city);
    fill(_pincodeController, gps.pincode);
    _gpsLat = gps.lat;
    _gpsLng = gps.lng;
  }
  AddressTag _selectedTag = AddressTag.home;

  /// The saved address being edited in the inline form (null = adding).
  UserAddress? _editing;

  void _startEditing(UserAddress addr) {
    setState(() {
      _editing = addr;
      _isAddingNew = true;
      _houseNoController.text = addr.houseNo.isNotEmpty ? addr.houseNo : addr.addressLine;
      _landmarkController.text = addr.houseNo.isNotEmpty ? addr.landmark : '';
      _localityController.text = addr.locality;
      _cityController.text = addr.city;
      _pincodeController.text = addr.pincode;
      _selectedTag = addr.tag;
    });
  }

  Future<void> _confirmDelete(UserAddress addr) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this address?'),
        content: Text('${addr.title} · ${addr.fullAddress}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: AppColors.destructive)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (_editing?.id == addr.id) setState(() => _editing = null);
    final synced = await ref.read(locationViewModelProvider.notifier).deleteAddress(addr);
    if (!synced) {
      messenger.showSnackBar(
        const SnackBar(content: Text("Removed here, but your account couldn't be updated. Try again later.")),
      );
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _houseNoController.dispose();
    _landmarkController.dispose();
    _localityController.dispose();
    _cityController.dispose();
    _pincodeController.dispose();
    super.dispose();
  }

  IconData _iconForTag(AddressTag tag) {
    switch (tag) {
      case AddressTag.home:
        return Icons.home_rounded;
      case AddressTag.work:
        return Icons.work_rounded;
      case AddressTag.parents:
        return Icons.favorite_rounded;
      case AddressTag.other:
        return Icons.location_on_rounded;
    }
  }

  Color _colorForTag(AddressTag tag) {
    switch (tag) {
      case AddressTag.home:
        return const Color(0xFF0F766E);
      case AddressTag.work:
        return const Color(0xFF2563EB);
      case AddressTag.parents:
        return const Color(0xFFEA580C);
      case AddressTag.other:
        return const Color(0xFF7C3AED);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locationState = ref.watch(locationViewModelProvider);
    // The location may arrive after the form opened: fill its empty fields.
    ref.listen(locationViewModelProvider.select((s) => s.savedAddresses.where((a) => a.id == 'gps').firstOrNull), (_, gps) {
      if (gps != null && _isAddingNew && _editing == null) setState(_prefillFromGps);
    });
    final locationNotifier = ref.read(locationViewModelProvider.notifier);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    final filteredAddresses = locationState.savedAddresses.where((addr) {
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase();
      return addr.title.toLowerCase().contains(q) ||
          addr.addressLine.toLowerCase().contains(q) ||
          addr.locality.toLowerCase().contains(q);
    }).toList();

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      padding: EdgeInsets.only(bottom: bottomInset),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
          const SizedBox(height: 10),
          Container(
            width: 44,
            height: 4.5,
            decoration: BoxDecoration(
              color: const Color(0xFFCBD5E1),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(height: 12),

          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Select Delivery Location',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                          color: AppColors.ink,
                          letterSpacing: -0.3,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Instant care services dispatched based on your area',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.close_rounded,
                    color: AppColors.mutedForeground,
                    size: 22,
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Search Bar
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Container(
              height: 46,
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: TextField(
                controller: _searchController,
                onChanged: (val) => setState(() => _searchQuery = val.trim()),
                onTapOutside: (_) =>
                    FocusManager.instance.primaryFocus?.unfocus(),
                decoration: InputDecoration(
                  hintText: 'Search area, street name, apartment...',
                  hintStyle: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF94A3B8),
                  ),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    color: Color(0xFF64748B),
                    size: 20,
                  ),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: const Icon(
                            Icons.clear_rounded,
                            size: 18,
                            color: Color(0xFF94A3B8),
                          ),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),

          const Divider(height: 1, color: Color(0xFFF1F5F9)),

          // Scrollable Body
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
              children: [
                // Quick Action 1: Use Current Location (GPS)
                InkWell(
                  onTap: locationState.isGpsDetecting
                      ? null
                      : () async {
                          try {
                            await locationNotifier.useCurrentGpsLocation();
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    e is String
                                        ? e
                                        : 'Could not get your location. Please add the address instead.',
                                  ),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                            return;
                          }
                          // Adding an address: stay on the form, now filled from GPS.
                          if (_isAddingNew && _editing == null) return;
                          if (context.mounted) {
                            Navigator.of(context).pop();
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  '📍 Location updated to current GPS position',
                                ),
                                backgroundColor: Color(0xFF0F766E),
                                behavior: SnackBarBehavior.floating,
                                duration: Duration(seconds: 2),
                              ),
                            );
                          }
                        },
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF4),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFBBF7D0)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: const BoxDecoration(
                            color: Color(0xFFDCFCE7),
                            shape: BoxShape.circle,
                          ),
                          child: locationState.isGpsDetecting
                              ? const Padding(
                                  padding: EdgeInsets.all(10),
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: Color(0xFF16A34A),
                                  ),
                                )
                              : const Icon(
                                  Icons.my_location_rounded,
                                  color: Color(0xFF16A34A),
                                  size: 20,
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                locationState.isGpsDetecting
                                    ? 'Detecting current GPS location...'
                                    : 'Use Current Location',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF15803D),
                                ),
                              ),
                              const SizedBox(height: 2),
                              const Text(
                                'Enable device GPS for quick 44-min nurse dispatch',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF166534),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: Color(0xFF16A34A),
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),

                // Quick Action 2: Add New Address
                InkWell(
                  onTap: () {
                    setState(() {
                      // Opening the form from here always starts a new address.
                      _isAddingNew = _editing != null || !_isAddingNew;
                      if (_editing != null) {
                        _editing = null;
                        _houseNoController.clear();
                        _landmarkController.clear();
                        _localityController.clear();
                        _cityController.clear();
                        _pincodeController.clear();
                        _selectedTag = AddressTag.home;
                        _prefillFromGps();
                      }
                    });
                  },
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: _isAddingNew
                          ? const Color(0xFFF8FAFC)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _isAddingNew
                            ? AppColors.primary
                            : const Color(0xFFE2E8F0),
                        width: _isAddingNew ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: AppColors.primary.withValues(alpha: 0.1),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _isAddingNew
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.add_location_alt_rounded,
                            color: AppColors.primary,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Add New Address',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.ink,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Add home, clinic, hospital or relatives house',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppColors.mutedForeground,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          _isAddingNew
                              ? Icons.expand_less_rounded
                              : Icons.expand_more_rounded,
                          color: AppColors.mutedForeground,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),

                // Inline Add Address Form
                if (_isAddingNew) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _editing == null ? 'Address Details' : 'Edit ${_editing!.title}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _houseNoController,
                          decoration: InputDecoration(
                            labelText: 'Flat / House No / Building',
                            hintText: 'e.g. Flat 301, Rosewood Apts',
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(
                                color: Color(0xFFCBD5E1),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _landmarkController,
                          decoration: InputDecoration(
                            labelText: 'Street & landmark (optional)',
                            hintText: 'e.g. Near Indiranagar Metro Station',
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(
                                color: Color(0xFFCBD5E1),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _localityController,
                          decoration: InputDecoration(
                            labelText: 'Locality (optional)',
                            hintText: 'e.g. Indiranagar',
                            filled: true,
                            fillColor: Colors.white,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: const BorderSide(
                                color: Color(0xFFCBD5E1),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextField(
                                controller: _cityController,
                                textCapitalization: TextCapitalization.words,
                                decoration: _fieldDecoration('City', 'e.g. Bengaluru'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: _pincodeController,
                                keyboardType: TextInputType.number,
                                maxLength: 6,
                                decoration: _fieldDecoration('Pincode', '560038').copyWith(counterText: ''),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Save As',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.mutedForeground,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            _buildTagChip(
                              'Home',
                              AddressTag.home,
                              Icons.home_rounded,
                            ),
                            const SizedBox(width: 8),
                            _buildTagChip(
                              'Parents',
                              AddressTag.parents,
                              Icons.favorite_rounded,
                            ),
                            const SizedBox(width: 8),
                            _buildTagChip(
                              'Work',
                              AddressTag.work,
                              Icons.work_rounded,
                            ),
                            const SizedBox(width: 8),
                            _buildTagChip(
                              'Other',
                              AddressTag.other,
                              Icons.location_on_rounded,
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            onPressed: () {
                              final problem = addressFormProblem(
                                houseNo: _houseNoController.text,
                                street: _landmarkController.text,
                                locality: _localityController.text,
                                city: _cityController.text,
                                pincode: _pincodeController.text,
                              );
                              if (problem != null) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(problem)),
                                );
                                return;
                              }
                              final messenger = ScaffoldMessenger.of(context);
                              final editing = _editing;
                              final Future<bool> save = editing == null
                                  ? locationNotifier.addNewAddress(
                                      houseNo: _houseNoController.text.trim(),
                                      landmark: _landmarkController.text.trim(),
                                      locality: _localityController.text.trim(),
                                      city: _cityController.text.trim(),
                                      pincode: _pincodeController.text.trim(),
                                      tag: _selectedTag,
                                      lat: _gpsLat,
                                      lng: _gpsLng,
                                    )
                                  : locationNotifier.updateAddress(
                                      editing,
                                      houseNo: _houseNoController.text.trim(),
                                      landmark: _landmarkController.text.trim(),
                                      locality: _localityController.text.trim(),
                                      city: _cityController.text.trim(),
                                      pincode: _pincodeController.text.trim(),
                                      tag: _selectedTag,
                                    );
                              Navigator.of(context).pop();
                              messenger.showSnackBar(
                                SnackBar(
                                  content: Text(
                                    editing == null ? '📍 Address saved and selected' : '📍 Address updated',
                                  ),
                                  backgroundColor: const Color(0xFF0F766E),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                              save.then((synced) {
                                if (synced) return;
                                messenger.showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      "Saved on this phone. We'll add it to your account when you're back online.",
                                    ),
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              });
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 0,
                            ),
                            child: Text(
                              _editing == null ? 'Save & Select Address' : 'Save Changes',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 20),

                // Saved Addresses Header
                const Row(
                  children: [
                    Text(
                      'SAVED ADDRESSES',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // Saved Addresses List
                ...filteredAddresses.map((addr) {
                  final isSelected = addr.id == locationState.currentAddress.id;
                  final tagColor = _colorForTag(addr.tag);

                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFFF0FDF4)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFF16A34A)
                            : const Color(0xFFE2E8F0),
                        width: isSelected ? 1.5 : 1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.02),
                          blurRadius: 4,
                          offset: const Offset(0, 1.5),
                        ),
                      ],
                    ),
                    child: InkWell(
                      onTap: () {
                        locationNotifier.selectAddress(addr);
                        Navigator.of(context).pop();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              '📍 Location changed to ${addr.title} (${addr.shortAddress})',
                            ),
                            backgroundColor: const Color(0xFF0F766E),
                            behavior: SnackBarBehavior.floating,
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: tagColor.withValues(alpha: 0.12),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                _iconForTag(addr.tag),
                                size: 18,
                                color: tagColor,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          addr.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.ink,
                                          ),
                                        ),
                                      ),
                                      if (addr.arrivalTime.isNotEmpty) ...[
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFEF3C7),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Text(
                                          '⚡ ${addr.arrivalTime}',
                                          style: const TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFFB45309),
                                          ),
                                        ),
                                      ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    addr.fullAddress,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF475569),
                                      height: 1.25,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (isSelected)
                              const Icon(
                                Icons.check_circle_rounded,
                                color: Color(0xFF16A34A),
                                size: 22,
                              )
                            else
                              const Icon(
                                Icons.radio_button_unchecked_rounded,
                                color: Color(0xFFCBD5E1),
                                size: 22,
                              ),
                            SizedBox(
                              width: 28,
                              height: 22,
                              child: PopupMenuButton<String>(
                                padding: EdgeInsets.zero,
                                iconSize: 20,
                                tooltip: 'Address options',
                                icon: const Icon(Icons.more_vert_rounded, color: Color(0xFF94A3B8)),
                                onSelected: (action) {
                                  if (action == 'edit') _startEditing(addr);
                                  if (action == 'delete') _confirmDelete(addr);
                                },
                                itemBuilder: (_) => [
                                  if (addr.id != 'gps') const PopupMenuItem(value: 'edit', child: Text('Edit')),
                                  const PopupMenuItem(value: 'delete', child: Text('Delete')),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTagChip(String label, AddressTag tag, IconData icon) {
    final isSelected = _selectedTag == tag;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _selectedTag = tag),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: isSelected ? AppColors.primary : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? AppColors.primary : const Color(0xFFCBD5E1),
            ),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                size: 16,
                color: isSelected ? Colors.white : const Color(0xFF64748B),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  color: isSelected ? Colors.white : const Color(0xFF475569),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
