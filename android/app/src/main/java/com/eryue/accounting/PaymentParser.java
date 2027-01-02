package com.eryue.accounting;

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * 纯 Java 的微信支付通知解析器（不依赖 Android），便于在 JVM 上用真实/样例文案单测。
 * 目标：微信支付成功通知 -> 金额（分）、商户、建议分类、付款账户；收款/退款/转账/红包等一律不记。
 */
public final class PaymentParser {
    private PaymentParser() {}

    public static final class Parsed {
        public boolean payment;
        public boolean expense;
        public long amountCents;
        public String merchant = "";
        public String categoryName = "其他支出";
        public String accountName = "零钱通";
        public String note = "";
        public String reason = "";
        public String raw = "";
    }

    private static final String[] EXCLUDE_WORDS = {
            "收款到账", "收款成功", "成功收款", "已收款", "收款码", "收款二维码", "二维码收款", "收钱码", "向你付款",
            "向你转账", "收到转账", "已收钱", "待收款", "发起收款", "群收款", "AA收款",
            "退款", "退回", "已退", "申请退",
            "红包", "领取了", "抢红包",
            "提现", "充值", "转入", "转出", "理财通", "零钱通转入", "零钱通转出",
            "还款成功", "信用卡还款", "验证码",
            "支付失败", "付款失败", "交易失败", "待支付", "未支付", "取消支付",
            "消费券", "优惠券", "领券", "立减金", "收益", "利息", "分红"
    };

    private static final String[] PAY_CUES = {
            "支付成功", "付款成功", "已支付", "已付款", "支付金额", "付款金额", "消费金额", "实付", "扣款", "支出", "完成支付", "已消费", "消费"
    };

    private static final String[] AMOUNT_BAD_PREFIX = {
            "余额", "优惠", "立减", "折扣", "积分", "红包", "额度", "满", "省", "返现", "待还", "可用", "剩余", "抵扣", "券", "原价"
    };

    private static final Pattern PAY_TO = Pattern.compile("向\\s*([^\\s，,。;；\\n]{1,24}?)\\s*(?:付款|支付)");
    private static final Pattern PAY_AT = Pattern.compile("在\\s*([^\\s，,。;；\\n]{1,24}?)\\s*(?:消费|付款|支付)");
    private static final Pattern PAY_TO_ALT = Pattern.compile("付款给\\s*([^\\s，,。;；\\n]{1,24})");
    private static final Pattern MERCHANT_LABEL = Pattern.compile("(?:收款方|商户名称|商户|商家名称|商家|商品名称|商品)\\s*[:：]?\\s*([^\\s，,。;；\\n]{1,30})");
    private static final Pattern METHOD_LABEL = Pattern.compile("(?:支付方式|付款方式)\\s*[:：]\\s*([^\\s，,。;；\\n]{1,20})");

    private static final Pattern LABELED_CURRENCY = Pattern.compile(
            "(?:已支付|支付成功|付款成功|支付金额|付款金额|消费金额|实付|扣款|支出|付款|支付)[^¥￥0-9]{0,10}(?:¥|￥|RMB|CNY)\\s*([0-9]+(?:\\.[0-9]{1,2})?)",
            Pattern.CASE_INSENSITIVE);
    private static final Pattern LABELED_YUAN = Pattern.compile(
            "(?:已支付|支付成功|付款成功|支付金额|付款金额|消费金额|实付|扣款|支出|付款|支付)[^0-9¥￥]{0,10}([0-9]+(?:\\.[0-9]{1,2})?)\\s*元",
            Pattern.CASE_INSENSITIVE);
    private static final Pattern CURRENCY_AMOUNT = Pattern.compile(
            "(?:¥|￥|RMB|CNY)\\s*([0-9]+(?:\\.[0-9]{1,2})?)", Pattern.CASE_INSENSITIVE);
    private static final Pattern YUAN_AMOUNT = Pattern.compile("([0-9]+(?:\\.[0-9]{1,2})?)\\s*元");

    private static final String[] GENERIC_TITLES = {
            "微信", "微信支付", "微信支付凭证", "服务通知", "支付通知", "微信团队", "通知", "支付成功", "付款成功"
    };

    private static final String[][] CATEGORY_KEYWORDS = {
            {"餐饮", "食堂", "餐厅", "饭店", "面馆", "拉面", "麻辣烫", "沙县", "肯德基", "麦当劳", "汉堡", "小吃", "烧烤", "火锅",
                    "美团", "饿了么", "外卖", "快餐", "咖啡", "瑞幸", "星巴克", "奶茶", "蜜雪", "茶百道", "霸王茶姬",
                    "早餐", "午餐", "晚餐", "早饭", "午饭", "晚饭", "零食", "水果", "甜品", "生鲜", "菜市场", "餐饮"},
            {"交通", "地铁", "公交", "滴滴", "打车", "高德", "出行", "铁路", "12306", "车票", "机票", "加油", "充电桩", "停车", "哈啰", "单车", "交通"},
            {"学习办公", "书店", "图书", "文具", "打印", "课程", "学费", "培训", "考试", "论文", "知网", "学习", "办公"},
            {"住房", "房租", "物业", "电费", "水费", "燃气", "话费", "流量", "宽带", "中国移动", "中国联通", "中国电信", "国家电网", "住房"},
            {"医疗健康", "医院", "药店", "药房", "诊所", "挂号", "体检", "牙科", "口腔", "医保", "医疗", "保健"},
            {"宠物", "宠物", "猫粮", "狗粮", "猫砂", "猫咪", "狗狗"},
            {"保险理财", "保险", "保费"},
            {"休闲娱乐", "电影", "影城", "游戏", "steam", "ktv", "爱奇艺", "腾讯视频", "优酷", "哔哩哔哩", "bilibili", "旅游", "酒店", "景区", "门票", "健身", "运动", "娱乐", "网吧"},
            {"购物", "淘宝", "天猫", "京东", "拼多多", "抖音", "商城", "超市", "便利店", "罗森", "全家", "7-11", "盒马", "山姆", "大润发", "永辉",
                    "数码", "电器", "服饰", "鞋", "包", "美妆", "护肤", "个护", "日用品", "百货", "商场", "购物"}
    };

    public static Parsed parseWechat(String title, String text, String bigText, String lines, String channelId) {
        Parsed p = new Parsed();
        String t = safe(title);
        String raw = joinDistinct(title, text, bigText, lines);
        p.raw = raw;
        if (raw.isEmpty()) {
            p.reason = "空通知";
            return p;
        }
        String normalized = normalizeWidth(raw);
        p.reason = "";

        String excluded = firstContained(normalized, EXCLUDE_WORDS);
        if (excluded != null) {
            p.reason = "排除词:" + excluded;
            return p;
        }

        String ch = safe(channelId).toLowerCase(Locale.ROOT);
        boolean wechatNotice = normalized.contains("微信支付") || t.contains("微信支付") || t.contains("支付凭证")
                || normalized.contains("微信支付凭证") || t.contains("服务通知") || ch.contains("wxpay") || ch.contains("wechatpay");
        // 仅处理能确认是微信支付通知的文本，避免把普通聊天里“已支付¥10”误当交易
        if (!wechatNotice) {
            p.reason = "非微信支付通知";
            return p;
        }

        boolean hasPayTo = PAY_TO.matcher(normalized).find();
        boolean hasPayAt = PAY_AT.matcher(normalized).find();
        boolean cue = hasPayTo || hasPayAt || containsAny(normalized, PAY_CUES)
                || normalized.contains("付款给") || normalized.contains("收款方") || normalized.contains("商户");
        if (!cue) {
            p.reason = "未识别到支付动词";
            return p;
        }

        long cents = parseAmountCents(normalized);
        if (cents <= 0) {
            p.reason = "未识别到金额";
            return p;
        }

        String merchant = extractMerchant(normalized, t);
        String method = extractMethod(normalized);
        String accountName = accountFromMethod(method);
        String category = classifyCategory(merchant + " " + normalized + " " + t);

        p.payment = true;
        p.expense = true;
        p.amountCents = cents;
        p.merchant = merchant;
        p.note = merchant.isEmpty() ? "微信支付" : merchant;
        p.accountName = accountName;
        p.categoryName = category;
        p.reason = "支付通知";
        return p;
    }

    /** 兼容旧版通知监听：微信/支付宝/云闪付通用支出识别。 */
    public static boolean looksLikeExpensePayment(String raw) {
        if (raw == null || raw.isEmpty()) return false;
        String s = normalizeWidth(raw);
        if (firstContained(s, EXCLUDE_WORDS) != null) return false;
        return containsAny(s, PAY_CUES) || s.contains("消费") || s.contains("付款") || s.contains("支付");
    }

    public static long parseAmountCents(String raw) {
        String s = normalizeWidth(raw);
        List<Pattern> labeled = Arrays.asList(LABELED_CURRENCY, LABELED_YUAN);
        for (Pattern pattern : labeled) {
            Long value = firstValidAmount(pattern, s, false);
            if (value != null) return value;
        }
        List<Pattern> generic = Arrays.asList(CURRENCY_AMOUNT, YUAN_AMOUNT);
        for (Pattern pattern : generic) {
            Long value = firstValidAmount(pattern, s, true);
            if (value != null) return value;
        }
        return 0L;
    }

    private static Long firstValidAmount(Pattern pattern, String s, boolean checkPrefix) {
        Matcher m = pattern.matcher(s);
        while (m.find()) {
            if (m.group(1) == null) continue;
            int start = m.start();
            String gap = s.substring(start, Math.min(m.start(1), s.length())).replaceAll("\\s+", "");
            String prefix = s.substring(Math.max(0, start - 10), start).replaceAll("\\s+", "");
            if (containsAny(gap, AMOUNT_BAD_PREFIX) || (checkPrefix && containsAny(prefix, AMOUNT_BAD_PREFIX))) continue;
            try {
                BigDecimal yuan = new BigDecimal(m.group(1));
                if (yuan.compareTo(BigDecimal.ZERO) <= 0 || yuan.compareTo(new BigDecimal("10000000")) > 0) continue;
                long cents = yuan.movePointRight(2).setScale(0, RoundingMode.UNNECESSARY).longValueExact();
                if (cents > 0) return cents;
            } catch (Exception ignored) {
            }
        }
        return null;
    }

    private static String extractMerchant(String normalized, String title) {
        String[] patterns = {"收款方", "商户名称", "商户", "商家名称", "商家", "商品名称", "商品"};
        Matcher labeled = MERCHANT_LABEL.matcher(normalized);
        if (labeled.find()) {
            String m = cleanMerchant(labeled.group(1));
            if (m != null) return m;
        }
        Matcher to = PAY_TO.matcher(normalized);
        if (to.find()) {
            String m = cleanMerchant(to.group(1));
            if (m != null) return m;
        }
        Matcher at = PAY_AT.matcher(normalized);
        if (at.find()) {
            String m = cleanMerchant(at.group(1));
            if (m != null) return m;
        }
        Matcher alt = PAY_TO_ALT.matcher(normalized);
        if (alt.find()) {
            String m = cleanMerchant(alt.group(1));
            if (m != null) return m;
        }
        if (!title.isEmpty() && !isGenericTitle(title)) {
            String m = cleanMerchant(title);
            if (m != null) return m;
        }
        return "微信支付";
    }

    private static String extractMethod(String normalized) {
        Matcher m = METHOD_LABEL.matcher(normalized);
        if (m.find()) return m.group(1);
        return "";
    }

    private static String accountFromMethod(String method) {
        if (method != null) {
            if (method.contains("建设银行")) return "建设银行";
            if (method.contains("工商银行")) return "工商银行";
            if (method.contains("定期存款")) return "定期存款";
            if (method.contains("零钱") || method.contains("微信")) return "零钱通";
        }
        return "零钱通";
    }

    private static String cleanMerchant(String raw) {
        if (raw == null) return null;
        String m = raw.trim().replaceAll("^[\\s:：,，.。;；\\-—_]+", "").replaceAll("[\\s:：,，.。;；\\-—_]+$", "");
        if (m.isEmpty()) return null;
        if (m.length() > 24) m = m.substring(0, 24);
        if (isGenericTitle(m)) return null;
        if (m.matches("^[0-9.¥￥]+$")) return null;
        if (m.contains("¥") || m.contains("￥")) return null;
        return m;
    }

    private static boolean isGenericTitle(String value) {
        String s = value.trim();
        for (String g : GENERIC_TITLES) {
            if (s.equals(g)) return true;
        }
        return s.contains("条新消息") || s.matches("^\\[?\\d+条.*");
    }

    private static String classifyCategory(String text) {
        String s = text.toLowerCase(Locale.ROOT);
        for (String[] row : CATEGORY_KEYWORDS) {
            for (int i = 1; i < row.length; i++) {
                if (s.contains(row[i].toLowerCase(Locale.ROOT))) return row[0];
            }
        }
        return "其他支出";
    }

    private static String joinDistinct(String... parts) {
        StringBuilder sb = new StringBuilder();
        List<String> seen = new ArrayList<>();
        for (String part : parts) {
            String s = safe(part);
            if (s.isEmpty() || seen.contains(s)) continue;
            seen.add(s);
            if (sb.length() > 0) sb.append(' ');
            sb.append(s);
        }
        return sb.toString().replaceAll("\\s+", " ").trim();
    }

    private static String normalizeWidth(String s) {
        if (s == null) return "";
        StringBuilder sb = new StringBuilder(s.length());
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            if (c >= '０' && c <= '９') sb.append((char) ('0' + (c - '０')));
            else if (c == '．') sb.append('.');
            else if (c == '，' && i > 0 && i + 1 < s.length() && Character.isDigit(s.charAt(i - 1)) && Character.isDigit(s.charAt(i + 1))) sb.append(',');
            else if (c == '￥') sb.append('¥');
            else sb.append(c);
        }
        return sb.toString().replaceAll("(?<=\\d),(?=\\d{3}(?:\\D|$))", "");
    }

    private static String safe(String s) {
        return s == null ? "" : s.trim();
    }

    private static boolean containsAny(String text, String[] words) {
        if (text == null) return false;
        for (String w : words) {
            if (text.contains(w)) return true;
        }
        return false;
    }

    private static String firstContained(String text, String[] words) {
        if (text == null) return null;
        for (String w : words) {
            if (text.contains(w)) return w;
        }
        return null;
    }
}
