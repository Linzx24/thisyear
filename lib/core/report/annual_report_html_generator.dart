import 'dart:convert';
import 'dart:io';

import '../analytics/advanced_social_metrics.dart';
import '../analytics/annual_blueprint_models.dart';
import '../analytics/social_analytics_models.dart';
import '../data/chat_repository.dart';
import '../data/data_integrity_checker.dart';
import '../privacy/privacy_anonymizer.dart';

/// 本地单文件 HTML 年度报告生成器（《见字如面》创新升级版）
///
/// 亮点特性：
/// - 十二月人物时钟转盘 SVG（1-12 点位嵌真实圆形头像，点击旋转指针联动当月原话）
/// - 当月代表原话优先强关联当月最常联系的 Top 1 联系人
/// - 9 维度好友荣誉榜（消息量/天数/连续/主动/被主动/深夜/表情包/语音/长消息）
/// - 关系变迁（升温 / 降温 / 久别重逢）
/// - 表达习惯透视（哈哈哈/晚安/谢谢/好累等 + 最常发给谁）
/// - 4 套主题一键切换 + 完整数据完整性体检
class AnnualReportHtmlGenerator {
  final PrivacyAnonymizer anonymizer;

  AnnualReportHtmlGenerator({PrivacyAnonymizer? anonymizer})
      : anonymizer = anonymizer ?? PrivacyAnonymizer();

  String buildHtml({
    required SocialAnalyticsReport socialReport,
    required ExtendedSocialReport extendedReport,
    AnnualBlueprintData? blueprintData,
    DataIntegrityReport? integrityReport,
    Map<String, ChatAvatar> avatars = const {},
    List<String>? customLetterParagraphs,
    bool anonymize = false,
    bool includeQuotes = false,
  }) {
    final year = socialReport.year;
    final maxHourIdx = socialReport.hourlyDistribution.indexOf(
      socialReport.hourlyDistribution.reduce((a, b) => a > b ? a : b),
    );
    final maxMonth = socialReport.monthlyDistribution.isEmpty
        ? 1
        : socialReport.monthlyDistribution.reduce((a, b) => a > b ? a : b);
    final peakMonth = socialReport.monthlyDistribution.indexOf(maxMonth) + 1;

    String resolveName(String wxid, String displayName) =>
        anonymize ? anonymizer.registerContact(wxid, displayName) : displayName;

    String resolveAvatar(String wxid) {
      if (anonymize) return '';
      final av = avatars[wxid];
      return (av != null && av.base64Data != null) ? av.base64Data! : '';
    }

    final topFriends = socialReport.topFriends(12);
    final peopleJson = topFriends.map((f) {
      return {
        'n': resolveName(f.wxid, f.displayName),
        'total': f.totalMessages,
        'sent': f.sentMessages,
        'recv': f.receivedMessages,
        'days': f.activeDays,
        'streak': f.maxStreakDays,
        'initPct': (f.myInitiationRatio * 100).round(),
        'trend': _trendLabel(f.trendType),
        'm': f.monthlyCounts,
        'a': resolveAvatar(f.wxid),
        'topics': blueprintData?.friendTopTopics[f.wxid] ?? const [],
      };
    }).toList();

    final monthlyLeaders = <Map<String, dynamic>>[];
    for (int m = 1; m <= 12; m++) {
      final match = extendedReport.monthlyTopFriends
          .where((e) => e.month == m)
          .toList();
      if (match.isEmpty) {
        monthlyLeaders.add({'n': '暂无', 'c': 0, 'a': ''});
      } else {
        final item = match.first;
        monthlyLeaders.add({
          'n': resolveName(item.wxid, item.displayName),
          'c': item.messageCount,
          'a': resolveAvatar(item.wxid),
        });
      }
    }

    final monthlyQuotesJson = <Map<String, dynamic>?>[];
    for (int m = 0; m < 12; m++) {
      final q = (blueprintData != null && m < blueprintData.monthlyQuotes.length)
          ? blueprintData.monthlyQuotes[m]
          : null;
      if (q == null) {
        monthlyQuotesJson.add(null);
      } else {
        final dt = DateTime.fromMillisecondsSinceEpoch(q.createTime * 1000);
        final dateStr =
            '${dt.year}.${dt.month.toString().padLeft(2, '0')}.${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
        monthlyQuotesJson.add({
          'm': m + 1,
          'text': anonymize ? anonymizer.sanitizeText(q.content) : q.content,
          'to': resolveName(q.sessionWxid, q.sessionDisplayName),
          'a': resolveAvatar(q.sessionWxid),
          'time': dateStr,
        });
      }
    }

    // 9 维度排行榜
    Map<String, List<Map<String, dynamic>>> multiDimRanks = {};
    if (blueprintData != null) {
      List<Map<String, dynamic>> pack(
        List<FriendMultiDimMetric> list,
        int Function(FriendMultiDimMetric) valFn,
        String unit,
      ) {
        return list.map((f) => {
              'n': resolveName(f.wxid, f.displayName),
              'a': resolveAvatar(f.wxid),
              'v': valFn(f),
              'u': unit,
            }).toList();
      }

      multiDimRanks = {
        '消息总量': pack(blueprintData.topBy((f) => f.totalValidMessages, limit: 8), (f) => f.totalValidMessages, '条'),
        '陪伴天数': pack(blueprintData.topBy((f) => f.activeDays, limit: 8), (f) => f.activeDays, '天'),
        '最长连续': pack(blueprintData.topBy((f) => f.maxStreakDays, limit: 8), (f) => f.maxStreakDays, '天'),
        '我最主动': pack(blueprintData.topBy((f) => f.myInitiations, limit: 8), (f) => f.myInitiations, '次'),
        '对方最主动': pack(blueprintData.topBy((f) => f.peerInitiations, limit: 8), (f) => f.peerInitiations, '次'),
        '深夜聊天': pack(blueprintData.topBy((f) => f.lateNightMessages, limit: 8), (f) => f.lateNightMessages, '条'),
        '互发表情包': pack(blueprintData.topBy((f) => f.emojiMessages, limit: 8), (f) => f.emojiMessages, '个'),
        '语音交流': pack(blueprintData.topBy((f) => f.voiceMessages, limit: 8), (f) => f.voiceMessages, '条'),
        '长消息': pack(blueprintData.topBy((f) => f.longMessages, limit: 8), (f) => f.longMessages, '条'),
      };
    }

    // 关系变迁：升温 / 降温 / 久别重逢
    final risingJson = socialReport.risingFriends(minMessages: 100, limit: 5).map((f) {
      final h1 = f.monthlyCounts.sublist(0, 6).fold<int>(0, (a, b) => a + b);
      final h2 = f.monthlyCounts.sublist(6, 12).fold<int>(0, (a, b) => a + b);
      return {
        'n': resolveName(f.wxid, f.displayName),
        'a': resolveAvatar(f.wxid),
        'meta': '上半年 ${_fmt(h1)} → 下半年 ${_fmt(h2)} 条',
      };
    }).toList();

    final coolingJson = socialReport.coolingFriends(minMessages: 100, limit: 5).map((f) {
      final h1 = f.monthlyCounts.sublist(0, 6).fold<int>(0, (a, b) => a + b);
      final h2 = f.monthlyCounts.sublist(6, 12).fold<int>(0, (a, b) => a + b);
      return {
        'n': resolveName(f.wxid, f.displayName),
        'a': resolveAvatar(f.wxid),
        'meta': '上半年 ${_fmt(h1)} → 下半年 ${_fmt(h2)} 条',
      };
    }).toList();

    final reconnectedJson = extendedReport.reconnectedFriends.take(5).map((r) {
      return {
        'n': resolveName(r.wxid, r.displayName),
        'a': resolveAvatar(r.wxid),
        'meta': '静默 ${r.silenceDays} 天后于 ${r.reconnectedDate.month}月${r.reconnectedDate.day}日重逢（+${r.messagesAfterReconnect} 条）',
      };
    }).toList();

    // 表达习惯透视
    final habitsJson = (blueprintData?.expressionHabits ?? const <ExpressionHabitStat>[])
        .where((h) => h.myCount > 0)
        .map((h) => {
              'label': h.label,
              'my': h.myCount,
              'peer': h.peerCount,
              'top': h.topTargetWxid == null
                  ? '暂无'
                  : resolveName(h.topTargetWxid!, h.topTargetName ?? h.topTargetWxid!),
              'topCnt': h.topTargetCount,
            })
        .toList();

    final topicsJson = (blueprintData?.topics ?? const <TopicActivityStat>[])
        .where((t) => t.totalHits > 0)
        .map((t) {
      final topName = t.topFriendWxid == null
          ? '暂无'
          : resolveName(t.topFriendWxid!, t.topFriendName ?? t.topFriendWxid!);
      return {
        'name': t.topicName,
        'total': t.totalHits,
        'm': t.monthlyHits,
        'top': topName,
      };
    }).toList();

    final wordsJson = extendedReport.myCatchphrases
        .take(18)
        .map((e) => {'w': e.phrase, 'c': e.count})
        .toList();

    final letterParas = customLetterParagraphs ??
        [
          '这一年，你在屏幕前敲下了 ${_fmt(socialReport.totalSent)} 条消息，也接住了 ${_fmt(socialReport.totalReceived)} 条来自他人的回应。',
          '最忙碌的 $peakMonth 月留下了 ${_fmt(maxMonth)} 条记录；在 $maxHourIdx 点的夜色里，你依然保持着 ${(extendedReport.myResponseTime.instantReplyRatio * 100).toStringAsFixed(1)}% 的一分钟内回复速度。',
          '有人在下半年慢慢走进了你的日常，也有 ${extendedReport.reconnectedFriends.length} 位老朋友在静默许久后重新聊了起来。记录不会替你定义任何一段关系，它只是忠实地留存了那些发生过的对话。',
          '愿你在下一年，依然保留随时开口的坦诚，也拥有把手机放下、好好生活的从容。',
        ];

    final payload = jsonEncode({
      'year': year,
      'includeQuotes': includeQuotes,
      'days': socialReport.dailyDistribution,
      'months': socialReport.monthlyDistribution,
      'hours': socialReport.hourlyDistribution,
      'leaders': monthlyLeaders,
      'quotes': monthlyQuotesJson,
      'people': peopleJson,
      'multiDim': multiDimRanks,
      'rising': risingJson,
      'cooling': coolingJson,
      'reconnected': reconnectedJson,
      'habits': habitsJson,
      'topics': topicsJson,
      'words': wordsJson,
      'letter': letterParas,
    });

    final textCount = blueprintData?.breakdown.textMessages ?? socialReport.totalMessages;
    final totalChars = blueprintData?.breakdown.totalTextChars ?? 0;
    final imgCount = blueprintData?.breakdown.imageMessages ?? 0;
    final voiceCount = blueprintData?.breakdown.voiceMessages ?? 0;
    final videoCount = blueprintData?.breakdown.videoMessages ?? 0;
    final emojiCount = blueprintData?.breakdown.emojiMessages ?? 0;
    final validCount = blueprintData?.breakdown.validMessages ?? socialReport.totalMessages;
    final weekdayCount = blueprintData?.weekdayMessages ?? 0;
    final weekendCount = blueprintData?.weekendMessages ?? 0;
    final weekendPct = (weekdayCount + weekendCount) == 0
        ? '0.0'
        : (weekendCount / (weekdayCount + weekendCount) * 100).toStringAsFixed(1);

    String formatEvCard(String title, MessageEvidence? ev) {
      if (ev == null) return '';
      final dt = DateTime.fromMillisecondsSinceEpoch(ev.createTime * 1000);
      final tStr =
          '${dt.month}月${dt.day}日 ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}';
      final toName = resolveName(ev.sessionWxid, ev.sessionDisplayName);
      final text = anonymize ? anonymizer.sanitizeText(ev.content) : ev.content;
      final esc = const HtmlEscape();
      return '''
      <div class="panel" style="padding:20px 22px">
        <div class="posthead"><span>$title</span><time>$tStr</time></div>
        <div class="quote" style="font-size:19px;margin:12px 0">“${esc.convert(text)}”</div>
        <small>发给 <b>${esc.convert(toName)}</b></small>
      </div>''';
    }

    final earlyLateHtml = (includeQuotes &&
            (blueprintData?.earliestMorningMsg != null ||
                blueprintData?.latestNightMsg != null))
        ? '''
    <div class="duo" style="margin-top:26px">
      ${formatEvCard('最早发出的一句清晨消息', blueprintData?.earliestMorningMsg)}
      ${formatEvCard('最晚发出的一句深夜消息', blueprintData?.latestNightMsg)}
    </div>'''
        : '';

    final peakDayLabel = extendedReport.peakDay == null
        ? '暂无'
        : '${extendedReport.peakDay!.date.month} 月 ${extendedReport.peakDay!.date.day} 日，共 ${_fmt(extendedReport.peakDay!.totalMessages)} 条';

    final integrityNote = integrityReport == null
        ? '本报告基于本地只读存档生成。'
        : '共扫描 ${integrityReport.totalSessions} 个会话、${_fmt(integrityReport.totalMessages)} 条记录；'
            '有效收发 ${_fmt(validCount)} 条；异常时间断层 ${integrityReport.timeGaps.length} 处，'
            '疑似重复消息 ${_fmt(integrityReport.duplicateMessageCount)} 条，'
            '头像完整度 ${integrityReport.missingAvatarSessionCount == 0 ? "100%" : "缺失 ${integrityReport.missingAvatarSessionCount} 个"}。';

    final lateNightRatio = socialReport.totalMessages == 0
        ? '0.0'
        : (socialReport.lateNightMessages / socialReport.totalMessages * 100)
            .toStringAsFixed(1);

    return '''<!doctype html>
<html lang="zh-CN" data-theme="letter">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'" />
<title>见字如面 · $year 微信年度报告</title>
<style>
:root,[data-theme="letter"]{--bg:#faf8f3;--ink:#292a25;--muted:#68675e;--accent:#ae482b;--clay:#d97757;--sage:#527568;--line:#dedbd1;--paper:#f1eee5;--serif:Georgia,STSong,SimSun,serif;--hand:STKaiti,KaiTi,serif}
[data-theme="starlight"]{--bg:#12141a;--ink:#f2efe9;--muted:#9aa0ad;--accent:#e5a95c;--clay:#d89645;--sage:#5c8599;--line:#2a2f3d;--paper:#1a1e28}
[data-theme="youth"]{--bg:#fbf7f0;--ink:#2b2622;--muted:#756b63;--accent:#c85a32;--clay:#e38b59;--sage:#658e75;--line:#e4d9c9;--paper:#fffdf9}
[data-theme="minimal"]{--bg:#ffffff;--ink:#141414;--muted:#666666;--accent:#141414;--clay:#404040;--sage:#8c8c8c;--line:#e5e5e5;--paper:#f7f7f7}
*{box-sizing:border-box}
body{margin:0;color:var(--ink);background:var(--bg);font:16px/1.75 "HarmonyOS Sans SC","Microsoft YaHei",sans-serif;font-variant-numeric:tabular-nums;transition:background .2s,color .2s}
main,header,footer{width:min(1120px,90%);margin:auto}
header,nav,.barhead,footer{display:flex;align-items:center;justify-content:space-between;gap:14px}
header{height:76px;border-bottom:1px solid var(--line)}
nav{gap:16px;font-size:13px;color:var(--muted);flex-wrap:wrap}
a,button,select{color:inherit;text-decoration:none;cursor:pointer;font:inherit}
button,select{padding:5px 10px;border:1px solid var(--line);border-radius:9px;background:transparent}
a:hover,button:hover{color:var(--accent)}
:focus-visible{outline:3px solid var(--clay);outline-offset:3px}
.mark{display:flex;align-items:center;gap:10px;font-weight:600;font-size:15px}
.mark svg{width:28px}
section{border-bottom:1px solid var(--line);padding:76px 0}
.duo{display:grid;grid-template-columns:1fr 1fr;gap:6%;align-items:center}
.tri{display:grid;grid-template-columns:repeat(3,1fr);gap:20px;margin-top:28px}
.cover{padding:42px 0 48px;gap:2%;grid-template-columns:48fr 52fr}
.k{font:600 12px/1.6 Arial,sans-serif;letter-spacing:.18em;color:var(--accent)}
h1,h2,h3,p{margin:0}
h1,h2,h3,.num{font-family:var(--serif);font-weight:normal}
h1{font-size:clamp(54px,7.2vw,96px);letter-spacing:.02em;line-height:1.25;margin:20px 0 18px}
h1 i{font:normal 12px/1.15 var(--hand);color:var(--bg);display:inline-block;vertical-align:top;margin:12px 0 0 8px;background:var(--accent);padding:5px 4px;border-radius:3px;transform:rotate(5deg)}
h2{font-size:clamp(28px,3.4vw,44px);line-height:1.38;margin:12px 0 18px}
h3{font-size:24px;line-height:1.45}
p{color:var(--muted);line-height:1.9;max-width:44em}
strong,b{font-weight:600;color:var(--ink)}
.intro{font-size:18px}
.cta{display:inline-block;margin-top:32px;background:var(--ink);color:var(--bg);border-radius:30px;padding:11px 22px;font-size:14px}
.cta:hover{background:var(--accent);color:#fff}
#dial,#monthWheel{width:100%;display:block}
.note,small,footer{font-size:13px;color:var(--muted)}
.metrics{display:grid;grid-template-columns:repeat(4,1fr);border-top:1px solid var(--line);padding:28px 0 0;margin-top:24px;grid-column:1/-1}
.metrics div{border-left:1px solid var(--line);padding-left:12%}
.metrics div:first-child{border:0;padding:0}
.num{font-size:clamp(28px,3.2vw,44px);line-height:1.3}
.metrics span{display:block;color:var(--muted);font-size:13px;margin-bottom:4px}
.panel{padding:28px;background:var(--paper);border-radius:18px;border:1px solid var(--line)}
.fold{margin-top:28px;display:grid;grid-template-columns:1fr 1fr;gap:5%;align-items:center}
.bar{display:flex;align-items:flex-end;height:180px;gap:1%;margin-top:18px}
.bar button{height:100%;min-width:0;flex:1;padding:0;border:0;display:flex;flex-direction:column;justify-content:flex-end;align-items:center;gap:6px;font-size:12px;color:var(--muted)}
.bar i{width:76%;background:var(--sage);display:block;border-radius:4px 4px 1px 1px;transition:background .15s}
.bar button:hover i,.bar [aria-pressed=true] i{background:var(--clay)}
.bar [aria-pressed=true]{color:var(--accent);font-weight:700}
.cal{display:grid;grid-template-columns:repeat(53,1fr);grid-template-rows:repeat(7,1fr);grid-auto-flow:column;gap:3px;margin:34px 0 10px}
.cal i{aspect-ratio:1;border-radius:22%;background:var(--clay);cursor:pointer}
.cal i:hover{outline:2px solid var(--ink)}
.people{display:grid;grid-template-columns:1fr 1fr;gap:5%;margin-top:28px}
.list{display:grid;grid-template-columns:1fr 1fr;gap:8px;align-content:start}
.list button{display:flex;align-items:center;text-align:left;gap:10px;padding:10px;border:1px solid transparent;font-size:14px;min-width:0}
.list span{display:block;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.list small{display:block;margin-top:2px}
.list button[aria-pressed=true],.tabs button[aria-pressed=true]{background:var(--paper);border-color:var(--line);color:var(--accent);font-weight:600}
.av{width:40px;height:40px;border-radius:50%;object-fit:cover;flex:none;background:#e7e2d7;display:inline-flex;align-items:center;justify-content:center;font-weight:600;color:#292a25}
.profile .av{width:56px;height:56px}
.profile .bar{height:124px}
.split{height:9px;display:flex;border-radius:10px;overflow:hidden;background:var(--sage);margin:16px 0 8px}
.split i{background:var(--clay)}
.phrase{display:grid;grid-template-columns:36fr 64fr;gap:48px;align-items:center;padding:36px 0}
.phrase-hero{position:relative;padding:42px 32px;background:var(--paper);border-radius:4px;border-left:3px solid var(--accent);text-align:center}
.phrase-hero .seal{display:inline-block;font:12px/1.2 var(--hand);color:var(--bg);background:var(--accent);padding:4px 8px;border-radius:2px;letter-spacing:.15em;margin-bottom:18px}
.phrase-hero .big{font:clamp(48px,5.2vw,68px)/1.2 var(--hand);color:var(--ink);letter-spacing:.06em;margin:8px 0 18px}
.phrase-hero .badge{font-family:var(--serif);font-size:15px;color:var(--muted);padding-top:16px;border-top:1px solid var(--line)}
.phrase-hero .badge b{font-size:26px;color:var(--accent);margin:0 4px}
.phrase-canvas{display:flex;flex-wrap:wrap;align-items:baseline;justify-content:center;gap:18px 28px;padding:12px 8px}
.ink-word{position:relative;font-family:var(--hand);line-height:1.25;transition:transform .25s ease,color .25s ease;cursor:default}
.ink-word:hover{transform:translateY(-4px);color:var(--accent)!important}
.ink-word small{font:11px/1 Arial,sans-serif;color:var(--muted);vertical-align:super;margin-left:3px;opacity:.75}
@media(max-width:820px){.phrase{grid-template-columns:1fr;gap:28px}}
.tabs{display:flex;flex-wrap:wrap;gap:8px;margin:20px 0;font-size:13.5px}
.rank-grid{display:grid;grid-template-columns:repeat(4,1fr);gap:12px}
.rank-card{display:flex;align-items:center;gap:10px;padding:12px;background:var(--paper);border:1px solid var(--line);border-radius:12px;min-width:0}
.rank-card strong{display:block;font-size:14px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.mini-list{display:flex;flex-direction:column;gap:12px;margin-top:16px}
.mini-item{display:flex;align-items:center;gap:10px;padding-bottom:10px;border-bottom:1px solid var(--line)}
.mini-item:last-child{border:0;padding:0}
.habit-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:14px;margin-top:24px}
.habit-card{padding:16px 18px;background:var(--paper);border:1px solid var(--line);border-radius:14px}
.quote{font:24px/1.6 var(--hand);color:var(--ink);margin:18px 0 22px;overflow-wrap:anywhere}
.posthead{display:flex;align-items:center;justify-content:space-between;gap:10px;color:var(--accent);font-size:13px;letter-spacing:.08em}
.posthead time{color:var(--muted);letter-spacing:.02em}
.address{display:flex;align-items:center;gap:10px;padding-top:14px;border-top:1px solid var(--line)}
.wall{display:grid;grid-template-columns:repeat(3,1fr);gap:20px;margin-top:28px}
.wall article{border-top:1px solid var(--line);padding:18px 8px;display:flex;flex-direction:column}
.wall .quote{font-size:19px;margin:14px 0 18px}
.wall .address{margin-top:auto;border:0;padding:0}
.wall .av{width:32px;height:32px}
.letter{padding:40px 0;max-width:740px;margin:auto}
.letter p{font:21px/2 var(--hand);color:var(--ink);margin:20px 0}
.letter .sign{text-align:right;color:var(--accent)}
details{margin:28px 0;padding:18px 22px;background:var(--paper);border-radius:14px;border:1px solid var(--line)}
summary{cursor:pointer;font-weight:600;font-size:14px}
details p{font-size:13.5px;margin:10px 0 0}
footer{padding:24px 0 60px}
/* 克制丝滑的滚动切入与卡片切换动效 */
.reveal{opacity:0;transform:translateY(36px);transition:opacity 1.35s cubic-bezier(.16,1,.3,1),transform 1.35s cubic-bezier(.16,1,.3,1)}
.reveal.in{opacity:1;transform:none}
.fade-swap{animation:fadeSwap .6s cubic-bezier(.16,1,.3,1)}
@keyframes fadeSwap{from{opacity:0;transform:translateY(12px)}to{opacity:1;transform:none}}
@keyframes dialDraw{from{opacity:0;transform:scale(.92)}to{opacity:1;transform:scale(1)}}
#dial{animation:dialDraw 1.6s cubic-bezier(.16,1,.3,1) both}
@media(prefers-reduced-motion:reduce){.reveal,.fade-swap,#dial{animation:none!important;transition:none!important;opacity:1!important;transform:none!important}}
@media(max-width:860px){.duo,.tri,.people,.fold,.cover{grid-template-columns:1fr;gap:24px}.rank-grid{grid-template-columns:1fr 1fr}section{padding:48px 0}nav a{display:none}.metrics{grid-template-columns:repeat(2,1fr);row-gap:20px}.metrics div:nth-child(3){border:0;padding:0}.wall{grid-template-columns:1fr 1fr}}
@media(max-width:520px){.wall,.rank-grid{grid-template-columns:1fr}}
@media print{header nav,.cta,footer,.tabs{display:none}body{print-color-adjust:exact}.reveal{opacity:1!important;transform:none!important}section,.panel,.wall article{break-inside:avoid}section{padding:28px 0}}
</style>
</head>
<body id="home">
<header>
  <div class="mark">
    <svg viewBox="0 0 36 36" fill="none" stroke="var(--accent)" stroke-width="2"><rect x="3" y="7" width="30" height="22" rx="4"/><path d="M4 10 18 21 32 10M4 27 14 18M32 27 22 18"/></svg>
    $year　微信年度报告
  </div>
  <nav>
    <a href="#months">十二月转盘</a>
    <a href="#people">九维好友榜</a>
    <a href="#relations">关系变迁</a>
    <a href="#topics">话题与习惯</a>
    <a href="#letter">年末的信</a>
    <select id="themeSel" aria-label="切换主题">
      <option value="letter">见字如面</option>
      <option value="starlight">星河回忆</option>
      <option value="youth">青春纪念册</option>
      <option value="minimal">极简年鉴</option>
    </select>
    <button onclick="window.print()">打印 / PDF</button>
  </nav>
</header>

<main>
  <section class="duo cover">
    <div>
      <div class="k">$year.01.01　—　12.31　/　${anonymize ? '匿名分享' : '私人珍藏'}</div>
      <h1>见字如面<i>${anonymize ? '匿<br>名' : '私<br>藏'}</i></h1>
      <p class="intro">这一年，你发出 <strong>${_fmt(socialReport.totalSent)}</strong> 条消息，<br>也收到了 <strong>${_fmt(socialReport.totalReceived)}</strong> 条消息。</p>
      <p style="margin-top:14px">最热闹的是 <strong>$maxHourIdx 点</strong>，全年活跃了 <strong>${socialReport.totalActiveDays} 天</strong>。<br>中位回复时间 <strong>${extendedReport.myResponseTime.medianSeconds} 秒</strong>，一分钟内秒回率 <strong>${(extendedReport.myResponseTime.instantReplyRatio * 100).toStringAsFixed(1)}%</strong>。</p>
      <a class="cta" href="#months">拨动十二月时钟　↓</a>
    </div>
    <figure style="margin:0">
      <svg id="dial" viewBox="-270 -270 540 540" role="img" aria-label="全年每日私聊消息量环形表盘"></svg>
      <figcaption class="note" style="text-align:center">一条刻度代表一天，顺时针从一月到十二月</figcaption>
    </figure>
    <div class="metrics">
      <div><span>有效私聊消息</span><div class="num">${_fmt(validCount)}</div></div>
      <div><span>纯文本总字数</span><div class="num">${_fmt(totalChars)}</div></div>
      <div><span>图片 / 语音 / 视频</span><div class="num" style="font-size:22px">${_fmt(imgCount)} / ${_fmt(voiceCount)} / ${_fmt(videoCount)}</div></div>
      <div><span>动画表情 · 周末占比</span><div class="num" style="font-size:22px">${_fmt(emojiCount)} · $weekendPct%</div></div>
    </div>
  </section>

  <section id="months">
    <div class="k">01　/　十二月陪伴时钟</div>
    <h2>一圈十二个月，谁陪你走过每个季节</h2>
    <p>像拨动闹钟一样点击转盘上的任意月份头像，指针会转向那个月，右侧同步重读当月你发给 TA 的代表性原话。</p>
    <div class="fold">
      <div>
        <svg id="monthWheel" viewBox="-250 -250 500 500" role="img" aria-label="十二个月最常联系的人时钟转盘"></svg>
      </div>
      <div class="panel" id="monthcard" style="display:flex;flex-direction:column;justify-content:center;min-height:300px"></div>
    </div>
    <div class="cal" id="cal"></div>
    <div class="barhead note">
      <span id="dayinfo">全年最热闹的一天 · $peakDayLabel</span>
      <span>从左至右按周排列 · 悬停查看每日条数</span>
    </div>
  </section>

  <section id="people">
    <div class="k">02　/　九维好友荣誉榜</div>
    <h2>不同维度下，那些常出现在你生活里的人</h2>
    <p>聊天频率不等于感情深度。点击下方维度标签，从陪伴天数、连续聊天、主动性、深夜与表情包等 9 个角度重新认识这一年。</p>
    <div class="tabs" id="dimTabs"></div>
    <div class="rank-grid" id="dimGrid"></div>

    <div class="people" style="margin-top:42px;padding-top:36px;border-top:1px solid var(--line)">
      <div id="list" class="list"></div>
      <div id="profile" class="panel profile"></div>
    </div>
  </section>

  <section id="relations">
    <div class="k">03　/　关系变迁</div>
    <h2>走近的人、渐渐沉默的人与久别重逢</h2>
    <p>记录只反映聊天频率的变化，不擅自揣测任何真实关系的性质。全年共有 <strong>${extendedReport.reconnectedFriends.length}</strong> 位静默超过 60 天后重新聊起来的联系人。</p>
    <div class="tri">
      <div class="panel"><h3>越聊越近</h3><small>下半年明显升温</small><div class="mini-list" id="risingList"></div></div>
      <div class="panel"><h3>渐渐沉默</h3><small>下半年联系明显减少</small><div class="mini-list" id="coolingList"></div></div>
      <div class="panel"><h3>久别重逢</h3><small>静默 ≥60 天后恢复活跃</small><div class="mini-list" id="reconnectList"></div></div>
    </div>
  </section>

  <section id="clock-sec">
    <div class="k">04　/　一天里的你</div>
    <h2>晚安之前，还有好几句</h2>
    <p>凌晨 0 点到 5 点，全年共有 <strong>${_fmt(socialReport.lateNightMessages)}</strong> 条消息（占 <strong>$lateNightRatio%</strong>）。点选下方柱体查看各小时分布。</p>
    <div class="bar" id="clock" style="margin-top:26px"></div>
    <div class="note" id="hourinfo" style="margin-top:10px">最活跃时段：$maxHourIdx:00 · 点击柱体查看详情</div>
    $earlyLateHtml
  </section>

  <section id="words-sec">
    <div class="k">05　/　年度口头禅</div>
    <h2>你最常单独发出的高频表达</h2>
    <p>统计口径：你单独发出的 2–10 字完整一条文本消息（已过滤基础停用词、表情代码与纯标点）。</p>
    <div class="phrase" id="words" style="margin-top:20px"></div>
  </section>

  <section id="topics">
    <div class="k">05　/　话题与表达习惯</div>
    <h2>你在不同月份关心过的事，以及你常说的那些词</h2>
    <div class="tabs" id="tabs"></div>
    <div class="duo">
      <div>
        <div id="topicinfo"></div>
        <div class="bar" id="topicbar"></div>
      </div>
      <div class="panel" id="topictip"></div>
    </div>
    <div class="habit-grid" id="habitGrid"></div>
  </section>

  ${includeQuotes ? '''
  <section id="wall-sec">
    <div class="k">06　/　聊天切片</div>
    <h2>那些月份里的对话片段</h2>
    <div class="wall" id="wall"></div>
  </section>''' : ''}

  <section id="letter">
    <div class="letter">
      <div class="k">07　/　写给十二月的你</div>
      <h2>把这一年折叠起来，寄给下一年的自己</h2>
      <div id="note"></div>
      <p class="sign">写在 $year 年岁末</p>
    </div>
  </section>

  <details id="integrity">
    <summary>数据范围、完整性体检与统计口径</summary>
    <p>$integrityNote</p>
    <p>主动开启对话口径：同一会话静默 ≥ 4 小时后的首条有效消息。回复时间口径：对方发消息后 12 小时内我方首次回复间隔。久别重逢口径：中间静默 ≥ 60 天且恢复后 ≥ 10 条互动。</p>
    <p>${anonymize ? '当前为匿名分享版，已在生成阶段彻底移除真实姓名与头像。' : '当前为本地私密版，所有资源均内嵌于单文件 HTML，未上传任何服务器。'}</p>
  </details>
</main>

<footer>
  <span>$year　·　见字如面本地离线年报</span>
  <a href="#home">回到开头 ↑</a>
</footer>

<script>
const D = $payload;
const fmt = n => n.toLocaleString('zh-CN');
const avatarEl = (a, name) => a
  ? `<img class="av" src="data:image/jpeg;base64,\${a}" alt="" />`
  : `<span class="av">\${(name||'?').slice(0,1)}</span>`;

document.getElementById('themeSel').addEventListener('change', e => {
  document.documentElement.setAttribute('data-theme', e.target.value);
});

// 1. 封面 365天环形表盘
(function renderDial(){
  const svg = document.getElementById('dial');
  const days = D.days || [];
  const maxD = Math.max(1, ...days);
  const n = days.length || 365;
  let out = `<circle r="112" fill="none" stroke="var(--line)" stroke-width="1"/>`;
  out += `<text x="0" y="-6" text-anchor="middle" font-family="Georgia,STSong,serif" font-size="34" fill="var(--ink)">\${D.year}</text>`;
  out += `<text x="0" y="18" text-anchor="middle" font-size="12" fill="var(--muted)">DAILY RHYTHM</text>`;
  for(let i=0;i<n;i++){
    const ang = (i/n)*Math.PI*2 - Math.PI/2;
    const len = 10 + Math.sqrt(days[i]/maxD)*118;
    const r1 = 118, r2 = r1 + len;
    const col = days[i] > maxD*0.55 ? 'var(--accent)' : (days[i] > maxD*0.25 ? 'var(--clay)' : 'var(--sage)');
    out += `<line x1="\${(Math.cos(ang)*r1).toFixed(1)}" y1="\${(Math.sin(ang)*r1).toFixed(1)}" x2="\${(Math.cos(ang)*r2).toFixed(1)}" y2="\${(Math.sin(ang)*r2).toFixed(1)}" stroke="\${col}" stroke-width="1.6" stroke-linecap="round" opacity="0.88"/>`;
  }
  for(let m=0;m<12;m++){
    const ang = (m/12)*Math.PI*2 - Math.PI/2;
    out += `<text x="\${(Math.cos(ang)*94).toFixed(1)}" y="\${(Math.sin(ang)*94+4).toFixed(1)}" text-anchor="middle" font-size="11" fill="var(--muted)">\${m+1}月</text>`;
  }
  svg.innerHTML = out;
})();

// 2. 十二月人物时钟转盘 SVG（1-12 点位嵌真实头像 + 可点击旋转指针）
(function renderMonthWheel(){
  const svg = document.getElementById('monthWheel');
  const card = document.getElementById('monthcard');
  const maxM = Math.max(1, ...D.months);
  let active = D.months.indexOf(maxM);

  function draw(){
    const R = 175;
    let defs = '<defs>';
    for(let i=0;i<12;i++){
      const ang = ((i+1)/12)*Math.PI*2 - Math.PI/2;
      const cx = (Math.cos(ang)*R).toFixed(1), cy = (Math.sin(ang)*R).toFixed(1);
      defs += `<clipPath id="mc\${i}"><circle cx="\${cx}" cy="\${cy}" r="24"/></clipPath>`;
    }
    defs += '</defs>';

    const handAng = ((active+1)/12)*Math.PI*2 - Math.PI/2;
    const hx = (Math.cos(handAng)*126).toFixed(1), hy = (Math.sin(handAng)*126).toFixed(1);

    let out = defs;
    out += `<circle r="175" fill="none" stroke="var(--line)" stroke-width="1.2" stroke-dasharray="4 4"/>`;
    out += `<circle r="115" fill="var(--paper)" stroke="var(--line)" stroke-width="1"/>`;
    out += `<line x1="0" y1="0" x2="\${hx}" y2="\${hy}" stroke="var(--accent)" stroke-width="3" stroke-linecap="round"/>`;
    out += `<circle r="6" fill="var(--accent)"/>`;
    out += `<text x="0" y="-22" text-anchor="middle" font-family="Georgia,STSong,serif" font-size="28" fill="var(--ink)">\${active+1} 月</text>`;
    out += `<text x="0" y="34" text-anchor="middle" font-size="13" fill="var(--muted)">\${fmt(D.months[active])} 条消息</text>`;

    for(let i=0;i<12;i++){
      const ang = ((i+1)/12)*Math.PI*2 - Math.PI/2;
      const cx = +(Math.cos(ang)*R).toFixed(1), cy = +(Math.sin(ang)*R).toFixed(1);
      const lx = +(Math.cos(ang)*(R+42)).toFixed(1), ly = +(Math.sin(ang)*(R+42)+4).toFixed(1);
      const lead = D.leaders[i] || {n:'?',c:0,a:''};
      const isAct = i === active;
      out += `<g class="mnode" data-m="\${i}" style="cursor:pointer">`;
      out += `<circle cx="\${cx}" cy="\${cy}" r="\${isAct?28:25}" fill="var(--bg)" stroke="\${isAct?'var(--accent)':'var(--line)'}" stroke-width="\${isAct?3:1.5}"/>`;
      if(lead.a){
        out += `<image href="data:image/jpeg;base64,\${lead.a}" x="\${cx-24}" y="\${cy-24}" width="48" height="48" clip-path="url(#mc\${i})" preserveAspectRatio="xMidYMid slice"/>`;
      } else {
        out += `<text x="\${cx}" y="\${cy+5}" text-anchor="middle" font-size="14" font-weight="600" fill="var(--ink)">\${lead.n.slice(0,1)}</text>`;
      }
      out += `<text x="\${lx}" y="\${ly}" text-anchor="middle" font-size="11.5" font-weight="\${isAct?700:400}" fill="\${isAct?'var(--accent)':'var(--muted)'}">\${i+1}月</text>`;
      out += `</g>`;
    }
    svg.innerHTML = out;
    svg.querySelectorAll('.mnode').forEach(g => {
      g.onclick = () => { active = +g.dataset.m; draw(); };
    });

    const lead = D.leaders[active] || {n:'暂无',c:0,a:''};
    const q = D.includeQuotes ? D.quotes[active] : null;
    const pct = D.months[active] ? (lead.c / D.months[active] * 100).toFixed(1) : '0.0';
    card.innerHTML = `
      <div class="posthead"><span>\${D.year} 年 \${active+1} 月 · 当月最常联系</span><time>\${q?q.time:''}</time></div>
      <div style="display:flex;align-items:center;gap:14px;margin-top:18px">
        \${avatarEl(lead.a, lead.n)}
        <div><h3 style="font-size:24px">\${lead.n}</h3><small>当月往来 \${fmt(lead.c)} 条 · 占全月 \${pct}%（全月共 \${fmt(D.months[active])} 条）</small></div>
      </div>
      \${q ? `<div class="quote">“\${q.text}”</div><div class="note">发给 <b>\${q.to}</b></div>` : `<p style="margin-top:20px;font-size:14.5px">在 \${D.year} 年 \${active+1} 月的 \${fmt(D.months[active])} 条记录里，<b>\${lead.n}</b> 是出现频率最高的联系人。</p>`}`;
  }
  draw();
})();

// 3. 53x7 热力图
(function renderCal(){
  const cal = document.getElementById('cal');
  const info = document.getElementById('dayinfo');
  const days = D.days || [];
  const maxD = Math.max(1, ...days);
  const start = new Date(D.year, 0, 1);
  cal.innerHTML = days.map((v,i)=>{
    const op = v===0 ? 0.08 : (0.18 + 0.82*Math.min(1, Math.sqrt(v/maxD))).toFixed(2);
    return `<i data-i="\${i}" style="opacity:\${op}"></i>`;
  }).join('');
  cal.addEventListener('mouseover', e=>{
    if(e.target.tagName!=='I') return;
    const idx = +e.target.dataset.i;
    const dt = new Date(start.getTime() + idx*86400000);
    info.textContent = `\${dt.getMonth()+1} 月 \${dt.getDate()} 日 · 共 \${fmt(days[idx])} 条私聊消息`;
  });
})();

// 4. 九维好友榜
(function renderMultiDim(){
  const tabs = document.getElementById('dimTabs');
  const grid = document.getElementById('dimGrid');
  const keys = Object.keys(D.multiDim || {});
  if(!keys.length) return;
  function show(k){
    [...tabs.children].forEach(b=>b.setAttribute('aria-pressed', b.dataset.k===k));
    const list = D.multiDim[k] || [];
    grid.innerHTML = list.map((x,i)=>`
      <div class="rank-card">
        <span style="color:var(--accent);font-weight:700;width:22px">#\${i+1}</span>
        \${avatarEl(x.a, x.n)}
        <div style="min-width:0"><strong>\${x.n}</strong><small>\${fmt(x.v)} \${x.u}</small></div>
      </div>`).join('');
  }
  tabs.innerHTML = keys.map(k=>`<button type="button" data-k="\${k}">\${k}</button>`).join('');
  [...tabs.children].forEach(b=>b.onclick=()=>show(b.dataset.k));
  show(keys[0]);
})();

// 5. 常聊的人 Top 12
(function renderPeople(){
  const list = document.getElementById('list');
  const profile = document.getElementById('profile');
  if(!D.people.length) return;
  function show(idx){
    [...list.children].forEach((b,i)=>b.setAttribute('aria-pressed', i===idx));
    const p = D.people[idx];
    const maxM = Math.max(1, ...p.m);
    const sendPct = p.total ? Math.round(p.sent/p.total*100) : 50;
    const bars = p.m.map((v,i)=>`<button type="button" disabled><i style="height:\${Math.max(4,Math.round(v/maxM*100))}%"></i><span>\${i+1}</span></button>`).join('');
    const tChips = (p.topics||[]).length
      ? `<div style="display:flex;flex-wrap:wrap;gap:6px;margin-top:14px">` + p.topics.map(x=>`<span style="font-size:12px;padding:3px 10px;border-radius:999px;background:var(--bg);border:1px solid var(--line);color:var(--ink)">\${x.t} <small>\${x.c}</small></span>`).join('') + `</div>`
      : '';
    profile.innerHTML = `
      <div style="display:flex;align-items:center;gap:14px">\${avatarEl(p.a, p.n)}<div><h3>\${p.n}</h3><small>全年 \${fmt(p.total)} 条 · 活跃 \${p.days} 天 · 最长连续 \${p.streak} 天 · \${p.trend}</small></div></div>
      \${tChips}
      <div class="split"><i style="width:\${sendPct}%"></i></div>
      <div class="barhead note"><span>我发出 \${fmt(p.sent)}（\${sendPct}%）</span><span>我方主动开启 \${p.initPct}%</span><span>对方发出 \${fmt(p.recv)}</span></div>
      <div class="bar">\${bars}</div>`;
  }
  list.innerHTML = D.people.map((p,i)=>`<button type="button" aria-pressed="\${i===0}">\${avatarEl(p.a, p.n)}<div style="min-width:0"><span>\${p.n}</span><small>\${fmt(p.total)} 条</small></div></button>`).join('');
  [...list.children].forEach((b,i)=>b.onclick=()=>show(i));
  show(0);
})();

// 6. 关系变迁
(function renderRelations(){
  const fill = (id, arr) => {
    document.getElementById(id).innerHTML = (arr||[]).map(x=>`
      <div class="mini-item">\${avatarEl(x.a, x.n)}<div style="min-width:0"><strong>\${x.n}</strong><small style="display:block">\${x.meta}</small></div></div>`).join('') || '<small>暂无显著变化</small>';
  };
  fill('risingList', D.rising);
  fill('coolingList', D.cooling);
  fill('reconnectList', D.reconnected);
})();

// 7. 24小时作息与口头禅
(function renderClock(){
  const bar = document.getElementById('clock');
  const info = document.getElementById('hourinfo');
  const maxH = Math.max(1, ...D.hours);
  const peak = D.hours.indexOf(maxH);
  bar.innerHTML = D.hours.map((v,i)=>`<button type="button" aria-pressed="\${i===peak}"><i style="height:\${Math.max(4,Math.round(v/maxH*100))}%"></i><span>\${i%3===0?i:''}</span></button>`).join('');
  [...bar.children].forEach((b,i)=>b.onclick=()=>{
    [...bar.children].forEach((x,j)=>x.setAttribute('aria-pressed', j===i));
    info.textContent = `\${String(i).padStart(2,'0')}:00 – \${String(i).padStart(2,'0')}:59 · 全年共 \${fmt(D.hours[i])} 条私聊消息`;
  });
  const wBox = document.getElementById('words');
  if(D.words && D.words.length){
    const top1 = D.words[0];
    const palette = ['var(--accent)','var(--ink)','var(--sage)','var(--ink)','var(--clay)','var(--muted)'];
    const offsets = [0,-6,8,-4,10,-8,4,-6,6,-2,8,-4,2];
    const rest = D.words.slice(1, 14).map((x,i)=>{
      const sz = Math.max(17, Math.round(38 - i * 1.65));
      const col = palette[i % palette.length];
      const dy = offsets[i % offsets.length];
      const op = i < 4 ? 1 : (i < 9 ? 0.85 : 0.65);
      return `<span class="ink-word" style="font-size:\${sz}px;color:\${col};opacity:\${op};transform:translateY(\${dy}px)">\${x.w}<small>\${x.c}</small></span>`;
    }).join('');
    wBox.innerHTML = `<div class="phrase-hero"><span class="seal">年度之最</span><div class="big">\${top1.w}</div><div class="badge">这一年，你一共说了 <b>\${top1.c}</b> 次</div></div><div class="phrase-canvas">\${rest}</div>`;
  }
})();

// 8. 话题与表达习惯
(function renderTopicsAndHabits(){
  const tabs = document.getElementById('tabs');
  const info = document.getElementById('topicinfo');
  const bar = document.getElementById('topicbar');
  const tip = document.getElementById('topictip');
  if(D.topics.length){
    function show(idx){
      [...tabs.children].forEach((b,i)=>b.setAttribute('aria-pressed', i===idx));
      const t = D.topics[idx];
      const maxM = Math.max(1, ...t.m);
      info.innerHTML = `<p><strong>\${t.name}</strong> 全年共出现 <strong>\${fmt(t.total)}</strong> 次，在 <strong>\${t.m.indexOf(maxM)+1} 月</strong>达到高点。</p>`;
      bar.innerHTML = t.m.map((v,i)=>`<button type="button" disabled><i style="height:\${Math.max(4,Math.round(v/maxM*100))}%"></i><span>\${i+1}月</span></button>`).join('');
      tip.innerHTML = `<div class="k">TOPIC INSIGHT</div><h3 style="margin:10px 0 8px">\${t.name}</h3><p>这一年和你聊“\${t.name}”最多的人是 <strong>\${t.top}</strong>。</p>`;
    }
    tabs.innerHTML = D.topics.map((t,i)=>`<button type="button" aria-pressed="\${i===0}">\${t.name} (\${t.total})</button>`).join('');
    [...tabs.children].forEach((b,i)=>b.onclick=()=>show(i));
    show(0);
  }
  document.getElementById('habitGrid').innerHTML = (D.habits||[]).map(h=>`
    <div class="habit-card">
      <div style="font-family:var(--hand);font-size:22px;color:var(--accent)">“\${h.label}”</div>
      <div style="margin-top:6px;font-size:13.5px">你说过 <strong>\${fmt(h.my)}</strong> 次 · 收到 <strong>\${fmt(h.peer)}</strong> 次</div>
      <small>最常发给：<b>\${h.top}</b>（\${fmt(h.topCnt)} 次）</small>
    </div>`).join('');
})();

// 9. 聊天切片 & 年末的信
(function renderWallAndLetter(){
  const wall = document.getElementById('wall');
  if(wall && D.includeQuotes){
    wall.innerHTML = D.quotes.filter(Boolean).map(q=>`
      <article>
        <div class="posthead"><span>\${q.m} 月</span><time>\${q.time}</time></div>
        <div class="quote">“\${q.text}”</div>
        <div class="address">\${avatarEl(q.a, q.to)}<span>发给 <b>\${q.to}</b></span></div>
      </article>`).join('');
  }
  document.getElementById('note').innerHTML = D.letter.map(p=>`<p>\${p}</p>`).join('');
})();

// 10. 滚动切入动效（IntersectionObserver）
(function initReveal(){
  const secs = [...document.querySelectorAll('main > section')];
  secs.forEach((s, idx) => {
    if(idx === 0) return; // 首屏直接展示
    s.classList.add('reveal');
  });
  if(!('IntersectionObserver' in window)){
    secs.forEach(s => s.classList.add('in'));
    return;
  }
  const io = new IntersectionObserver(entries => {
    entries.forEach(e => {
      if(e.isIntersecting){
        e.target.classList.add('in');
        io.unobserve(e.target);
      }
    });
  }, { threshold: 0.12, rootMargin: '0px 0px -40px 0px' });
  secs.slice(1).forEach(s => io.observe(s));
})();
</script>
</body>
</html>''';
  }

  Future<File> exportToFile({
    required String outputPath,
    required SocialAnalyticsReport socialReport,
    required ExtendedSocialReport extendedReport,
    AnnualBlueprintData? blueprintData,
    DataIntegrityReport? integrityReport,
    Map<String, ChatAvatar> avatars = const {},
    List<String>? customLetterParagraphs,
    bool anonymize = false,
    bool includeQuotes = false,
  }) async {
    final html = buildHtml(
      socialReport: socialReport,
      extendedReport: extendedReport,
      blueprintData: blueprintData,
      integrityReport: integrityReport,
      avatars: avatars,
      customLetterParagraphs: customLetterParagraphs,
      anonymize: anonymize,
      includeQuotes: includeQuotes,
    );
    final file = File(outputPath);
    await file.parent.create(recursive: true);
    return file.writeAsString(html);
  }

  static String _fmt(int n) {
    final s = n.toString();
    final buf = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }

  static String _trendLabel(RelationshipTrendType type) {
    return switch (type) {
      RelationshipTrendType.rising => '越聊越近',
      RelationshipTrendType.cooling => '慢慢变淡',
      RelationshipTrendType.steady => '细水长流',
      RelationshipTrendType.newFriend => '下半年新认识',
      RelationshipTrendType.fadedOut => '下半年较少联系',
    };
  }
}
