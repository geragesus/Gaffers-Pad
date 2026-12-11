import 'package:flutter/material.dart';

import '../../services/color_profile_service.dart';

/// A dropdown widget for choosing a [ColorProfile].
///
/// Displays all three profiles (sRGB, Adobe RGB, DCI-P3) using a
/// [DropdownButton] and notifies the caller via [onChanged] when the
/// selection changes.
///
/// Implements Requirement 75.2 (profile selection UI).
class ColorProfileSelector extends StatelessWidget {
  /// The currently selected profile.
  final ColorProfile selectedProfile;

  /// Called when the user picks a different profile.
  final ValueChanged<ColorProfile> onChanged;

  /// Optional [ColorProfileService] instance used to resolve display names.
  /// Defaults to a const instance if not provided.
  final ColorProfileService service;

  const ColorProfileSelector({
    super.key,
    required this.selectedProfile,
    required this.onChanged,
    this.service = const ColorProfileService(),
  });

  @override
  Widget build(BuildContext context) {
    return DropdownButton<ColorProfile>(
      value: selectedProfile,
      onChanged: (profile) {
        if (profile != null) {
          onChanged(profile);
        }
      },
      items: service.availableProfiles.map((profile) {
        return DropdownMenuItem<ColorProfile>(
          value: profile,
          child: Text(service.profileName(profile)),
        );
      }).toList(),
    );
  }
}
