import 'package:flutter/foundation.dart';

/// Размеры объекта (ширина и высота в метрах)
@immutable
class Dimensions {
  final double width;
  final double height;

  const Dimensions(this.width, this.height);

  factory Dimensions.fromJson(Map<String, dynamic> json) => Dimensions(
        (json['width'] as num).toDouble(),
        (json['height'] as num).toDouble(),
      );

  Map<String, dynamic> toJson() => {'width': width, 'height': height};

  Dimensions copyWith({double? width, double? height}) =>
      Dimensions(width ?? this.width, height ?? this.height);

  double get area => width * height;

  @override
  bool operator ==(Object other) =>
      other is Dimensions && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => 'Dimensions($widthм x $heightм)';
}
