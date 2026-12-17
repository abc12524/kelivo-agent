import 'package:Kelivo/core/services/tools/skill_env.dart';
import 'package:Kelivo/core/services/tools/skill_tool.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SkillTool.buildRunnerRequest', () {
    test('仅对 nohup_run 注入 _ctx.session_id，并带上 NOHUP_RUN_HOME', () {
      final args = <String, dynamic>{'action': 'run', 'command': 'echo hi'};
      final request = SkillTool.buildRunnerRequest(
        skill: 'nohup_run',
        arguments: args,
        sessionId: 'conv-123',
        nohupRunHome: r'C:\Users\me\.nohup_run',
      );

      final effective = request['arguments'] as Map<String, dynamic>;
      expect(effective['command'], 'echo hi');
      expect(effective['_ctx'], {'session_id': 'conv-123'});
      expect(
        (request['env'] as Map<String, dynamic>)[SkillEnv.nohupRunHomeKey],
        r'C:\Users\me\.nohup_run',
      );
      // 不修改调用方原始参数
      expect(args.containsKey('_ctx'), isFalse);
    });

    test('白名单外 skill 不注入 _ctx', () {
      final request = SkillTool.buildRunnerRequest(
        skill: 'weather',
        arguments: {'city': 'wuhan'},
        sessionId: 'conv-123',
        nohupRunHome: '/tmp/.nohup_run',
      );
      final effective = request['arguments'] as Map<String, dynamic>;
      expect(effective.containsKey('_ctx'), isFalse);
      expect(effective['city'], 'wuhan');
    });

    test('无会话 id 时不写 _ctx', () {
      final request = SkillTool.buildRunnerRequest(
        skill: 'nohup_run',
        arguments: {'action': 'run'},
        sessionId: '   ',
        nohupRunHome: '/tmp/.nohup_run',
      );
      final effective = request['arguments'] as Map<String, dynamic>;
      expect(effective.containsKey('_ctx'), isFalse);
    });
  });

  group('SkillEnv.resolveNohupRunHome', () {
    test('显式 NOHUP_RUN_HOME 优先', () async {
      final home = await SkillEnv.resolveNohupRunHome(
        environment: {
          SkillEnv.nohupRunHomeKey: '/custom/nohup',
          'HOME': '/home/me',
        },
        platform: TargetPlatform.linux,
      );
      expect(home, '/custom/nohup');
    });

    test('桌面端回退到 HOME/.nohup_run', () async {
      final home = await SkillEnv.resolveNohupRunHome(
        environment: {'HOME': '/home/me'},
        platform: TargetPlatform.linux,
      );
      expect(home, '/home/me/.nohup_run');
    });

    test('Windows 桌面端使用 USERPROFILE', () async {
      final home = await SkillEnv.resolveNohupRunHome(
        environment: {'USERPROFILE': r'C:\Users\me'},
        platform: TargetPlatform.windows,
      );
      expect(home, r'C:\Users\me\.nohup_run');
    });

    test('Android 使用 AppData 目录，避免 Python HOME 不一致', () async {
      final home = await SkillEnv.resolveNohupRunHome(
        environment: const {},
        platform: TargetPlatform.android,
        androidAppDataPath: () async => '/data/user/0/com.psyche.kelivo/files',
      );
      expect(home, '/data/user/0/com.psyche.kelivo/files/nohup_run');
    });
  });
}
