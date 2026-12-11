import 'package:flutter/material.dart';

/// Resizable divider between panels (horizontal - for left/right panels)
class HorizontalResizeHandle extends StatefulWidget {
  final double minWidth;
  final double maxWidth;
  final ValueChanged<double> onResize;

  const HorizontalResizeHandle({
    required this.onResize,
    this.minWidth = 150.0,
    this.maxWidth = 600.0,
    super.key,
  });

  @override
  State<HorizontalResizeHandle> createState() => _HorizontalResizeHandleState();
}

class _HorizontalResizeHandleState extends State<HorizontalResizeHandle> {
  bool _isHovering = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _isHovering = true),
      onExit: (_) => setState(() => _isHovering = false),
      child: GestureDetector(
        onHorizontalDragUpdate: (details) {
          widget.onResize(details.delta.dx);
        },
        child: Container(
          width: 8,
          color: _isHovering
              ? const Color(0xFF505050)
              : const Color(0xFF2E2E2E),
          child: Center(
            child: Container(
              width: 3,
              height: 40,
              decoration: BoxDecoration(
                color: _isHovering
                    ? const Color(0xFF707070)
                    : const Color(0xFF404040),
                borderRadius: BorderRadius.circular(1.5),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Resizable divider between panels (vertical - for top/bottom panels)
class VerticalResizeHandle extends StatefulWidget {
  final double minHeight;
  final double maxHeight;
  final ValueChanged<double> onResize;

  const VerticalResizeHandle({
    required this.onResize,
    this.minHeight = 80.0,
    this.maxHeight = 600.0,
    super.key,
  });

  @override
  State<VerticalResizeHandle> createState() => _VerticalResizeHandleState();
}

class _VerticalResizeHandleState extends State<VerticalResizeHandle> {
  bool _isHovering = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeRow,
      onEnter: (_) => setState(() => _isHovering = true),
      onExit: (_) => setState(() => _isHovering = false),
      child: GestureDetector(
        onVerticalDragUpdate: (details) {
          widget.onResize(details.delta.dy);
        },
        child: Container(
          height: 8,
          color: _isHovering
              ? const Color(0xFF505050)
              : const Color(0xFF2E2E2E),
          child: Center(
            child: Container(
              width: 40,
              height: 3,
              decoration: BoxDecoration(
                color: _isHovering
                    ? const Color(0xFF707070)
                    : const Color(0xFF404040),
                borderRadius: BorderRadius.circular(1.5),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
