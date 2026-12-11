/// Property-based test for project structure integrity.
///
/// **Feature: gaffers-pad-lighting-editor, Property 0: Project structure integrity**
///
/// **Validates: Requirements 18.1**
///
/// Requirement 18.1: THE System SHALL implement each editing tool
/// (Wall, Opening, Actor, Camera, Fixture) as a separate class.
///
/// This test verifies that:
/// 1. All five required tool classes exist and are instantiable.
/// 2. Each tool is a distinct type (no two tools share the same runtime type).
/// 3. Every tool correctly implements the abstract [Tool] interface.
/// 4. The tool name and icon properties are non-empty (basic interface compliance).
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:gaffers_pad/services/tools/actor_tool.dart';
import 'package:gaffers_pad/services/tools/camera_tool.dart';
import 'package:gaffers_pad/services/tools/fixture_tool.dart';
import 'package:gaffers_pad/services/tools/opening_tool.dart';
import 'package:gaffers_pad/services/tools/tool.dart';
import 'package:gaffers_pad/services/tools/wall_tool.dart';

import 'test_utils.dart';

void main() {
  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  /// Returns one fresh instance of every required editing tool.
  List<Tool> createAllTools() => [
        const WallTool(),
        const OpeningTool(),
        const ActorTool(),
        const CameraTool(),
        const FixtureTool(),
      ];

  // ---------------------------------------------------------------------------
  // Property 0: Project structure integrity
  // ---------------------------------------------------------------------------

  group('Property 0: Project structure integrity', () {
    // -- Sub-property A: all five tools are instantiable ----------------------
    test('All five required tool classes are instantiable', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 0,
        propertyName: 'Project structure integrity – all tools instantiable',
        requirements: ['18.1'],
        iterations: 100,
        testFunction: () {
          final tools = createAllTools();
          expect(
            tools.length,
            equals(5),
            reason:
                'Exactly 5 tool instances must be created (Wall, Opening, Actor, Camera, Fixture)',
          );
          for (final tool in tools) {
            expect(
              tool,
              isNotNull,
              reason: 'Every tool instance must be non-null',
            );
          }
        },
      );
    });

    // -- Sub-property B: each tool is a subtype of Tool ----------------------
    test('Each tool class is a distinct subtype of Tool', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 0,
        propertyName: 'Project structure integrity – Tool subtype',
        requirements: ['18.1'],
        iterations: 100,
        testFunction: () {
          final tools = createAllTools();
          for (final tool in tools) {
            expect(
              tool,
              isA<Tool>(),
              reason:
                  '${tool.runtimeType} must be a subtype of the abstract Tool class',
            );
          }
        },
      );
    });

    // -- Sub-property C: all tool runtime types are pairwise distinct ---------
    test('All five tool classes have distinct runtime types', () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 0,
        propertyName: 'Project structure integrity – distinct types',
        requirements: ['18.1'],
        iterations: 100,
        testFunction: () {
          final tools = createAllTools();
          final runtimeTypes = tools.map((t) => t.runtimeType).toList();

          // Every pair must differ
          for (var i = 0; i < runtimeTypes.length; i++) {
            for (var j = i + 1; j < runtimeTypes.length; j++) {
              expect(
                runtimeTypes[i],
                isNot(equals(runtimeTypes[j])),
                reason:
                    'Tool at index $i (${runtimeTypes[i]}) and tool at index $j '
                    '(${runtimeTypes[j]}) must be different types',
              );
            }
          }
        },
      );
    });

    // -- Sub-property D: concrete type identity checks ----------------------
    test(
        'WallTool, OpeningTool, ActorTool, CameraTool, FixtureTool are each their own class',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 0,
        propertyName: 'Project structure integrity – concrete class identity',
        requirements: ['18.1'],
        iterations: 100,
        testFunction: () {
          expect(const WallTool(), isA<WallTool>());
          expect(const OpeningTool(), isA<OpeningTool>());
          expect(const ActorTool(), isA<ActorTool>());
          expect(const CameraTool(), isA<CameraTool>());
          expect(const FixtureTool(), isA<FixtureTool>());

          // None of the tools should be mistaken for another
          expect(const WallTool(), isNot(isA<OpeningTool>()));
          expect(const WallTool(), isNot(isA<ActorTool>()));
          expect(const WallTool(), isNot(isA<CameraTool>()));
          expect(const WallTool(), isNot(isA<FixtureTool>()));

          expect(const OpeningTool(), isNot(isA<WallTool>()));
          expect(const OpeningTool(), isNot(isA<ActorTool>()));
          expect(const OpeningTool(), isNot(isA<CameraTool>()));
          expect(const OpeningTool(), isNot(isA<FixtureTool>()));

          expect(const ActorTool(), isNot(isA<WallTool>()));
          expect(const ActorTool(), isNot(isA<OpeningTool>()));
          expect(const ActorTool(), isNot(isA<CameraTool>()));
          expect(const ActorTool(), isNot(isA<FixtureTool>()));

          expect(const CameraTool(), isNot(isA<WallTool>()));
          expect(const CameraTool(), isNot(isA<OpeningTool>()));
          expect(const CameraTool(), isNot(isA<ActorTool>()));
          expect(const CameraTool(), isNot(isA<FixtureTool>()));

          expect(const FixtureTool(), isNot(isA<WallTool>()));
          expect(const FixtureTool(), isNot(isA<OpeningTool>()));
          expect(const FixtureTool(), isNot(isA<ActorTool>()));
          expect(const FixtureTool(), isNot(isA<CameraTool>()));
        },
      );
    });

    // -- Sub-property E: basic interface compliance (name & icon) -------------
    test('Every tool satisfies the Tool interface contract (name and icon)',
        () {
      PropertyTestUtils.runPropertyTest(
        propertyNumber: 0,
        propertyName: 'Project structure integrity – interface compliance',
        requirements: ['18.1'],
        iterations: 100,
        testFunction: () {
          final tools = createAllTools();
          for (final tool in tools) {
            expect(
              tool.name,
              isNotEmpty,
              reason: '${tool.runtimeType}.name must not be empty',
            );
            expect(
              tool.icon,
              isNotNull,
              reason: '${tool.runtimeType}.icon must not be null',
            );
          }
        },
      );
    });
  });
}
