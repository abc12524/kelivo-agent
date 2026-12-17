import 'package:Kelivo/core/models/chat_message.dart';
import 'package:Kelivo/core/services/openviking/recall.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Recall injection detection', () {
    test('正文中段引用协议标签不算注入内容', () {
      const text =
          '下面解释注入协议：\n'
          '系统提醒使用 <system-reminder> 包裹，skill 名单使用 '
          '<available_skills>，用户提示使用 <user_tips>。\n'
          '正文继续。';

      expect(Recall.isInjectedContent(text), isFalse);
      expect(Recall.isInjectedMessage('assistant', text), isFalse);
      expect(Recall.isInjectedMessage('tool', text), isFalse);
    });

    test('只认消息开头的注入包裹格式', () {
      expect(
        Recall.isInjectedContent('<system-reminder>\n<available_skills>'),
        isTrue,
      );
      expect(
        Recall.isInjectedContent('  <system-reminder>\n<user_tips>'),
        isTrue,
      );
      expect(Recall.isInjectedContent('[自动检索的候选记忆(相关性未经验证)]\n...'), isTrue);
      expect(Recall.isInjectedContent('<available_skills>\n- `x`'), isTrue);
      expect(Recall.isInjectedContent('<available_openviking>\n...'), isTrue);
      expect(Recall.isInjectedContent('<user_tips>\n...'), isTrue);
      expect(Recall.isInjectedContent('## 相关记忆\n- [viking://x]'), isFalse);
    });

    test('角色优先：assistant 永不因内容被判为注入消息', () {
      const assistantContent =
          '回答里引用 <system-reminder>、'
          '<available_skills>、<user_tips> 和 <available_openviking>。';
      expect(Recall.isInjectedMessage('assistant', assistantContent), isFalse);
      expect(Recall.isInjectedMessage('tool', assistantContent), isFalse);
      expect(
        Recall.isInjectedMessage(ChatMessage.roleInjectUser, assistantContent),
        isTrue,
      );
    });

    test('user 仅在旧版注入前缀格式下被判为注入消息', () {
      expect(
        Recall.isInjectedMessage('user', '<system-reminder>\n<user_tips>'),
        isTrue,
      );
      expect(Recall.isInjectedMessage('user', '[自动检索的候选记忆]\n内容'), isTrue);
      expect(
        Recall.isInjectedMessage('user', '请解释 <available_skills> 标签'),
        isFalse,
      );
    });
  });
}
