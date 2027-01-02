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
 * 纯 Java 的支付通知解析器（不依赖 Android），支持微信、支付宝、云闪付、京东、淘宝、淘宝闪购。
 * 目标：支付成功/对外转账通知 -> 金额（分）、商户/收款人、建议分类、付款账户；
 * 收款、向你转账、退款、红包、物流、营销、理财转入转出等不记。
 */
public final class PaymentParser {
    private PaymentParser() {}

    public static final String PKG_WECHAT = "com.tencent.mm";
    public static final String PKG_ALIPAY = "com.eg.android.AlipayGphone";
    public static final String PKG_UNIONPAY = "com.unionpay";
    public static final String PKG_JD = "com.jingdong.app.mall";
    public static final String PKG_JD_FINANCE = "com.jd.jrapp";
    public static final String PKG_TAOBAO = "com.taobao.taobao";
    public static final String PKG_ELE = "me.ele";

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
        public String sourceName = "";
        public String packageName = "";
    }

    private static final String[] COMMON_EXCLUDE = {
            "收款到账", "收款成功", "成功收款", "已收款", "收款码", "收款二维码", "二维码收款", "收钱码", "向你付款",
            "向你转账", "收到转账", "收到一笔转账", "已收钱", "待收款", "发起收款", "群收款", "AA收款",
            "给你转账", "转给你", "转账给你", "向我转账", "给我转账", "转给我", "转账给我",
            "退款", "退回", "已退", "申请退", "退货",
            "红包", "领取了", "抢红包",
            "提现", "转入", "转出", "理财通", "零钱通转入", "零钱通转出",
            "还款成功", "信用卡还款", "白条还款", "金条还款", "花呗还款", "借呗还款", "自动还款", "账单还款",
            "验证码", "支付失败", "付款失败", "交易失败", "待支付", "待付款", "未支付", "未付款", "取消支付",
            "订单取消", "订单关闭", "交易关闭", "已取消",
            "消费券", "优惠券", "领券", "立减金", "收益", "利息", "分红", "工资", "到账"
    };

    private static final String[] PROMO_EXCLUDE = {
            "抽奖", "免单", "晒单", "中奖", "瓜分", "开奖", "领红包", "抢红包", "福利", "送你", "消费券", "优惠券",
            "领券", "立减金", "秒杀", "直播", "签到", "积分兑换", "推荐", "赢"
    };

    private static final String[] SHOPPING_EXCLUDE = {
            "物流", "快递", "已发货", "签收", "派送", "配送中", "骑手", "已送达", "取餐", "接单", "出餐", "拣货",
            "待收货", "确认收货", "评价", "晒单", "催付", "请尽快支付", "请付款", "订单已提交", "下单成功", "提交成功",
            "商家已接单", "等待商家", "备餐", "已出餐"
    };

    private static final String[] EXPENSE_CUES = {
            "支付成功", "付款成功", "已支付", "已付款", "支付金额", "付款金额", "消费金额", "实付", "扣款", "支出",
            "完成支付", "已消费", "消费", "交易成功", "支付完成", "付款完成", "成功付款", "订单已支付", "订单支付成功",
            "已完成支付", "付款给"
    };

    private static final String[] SHOPPING_CUES = {
            "支付成功", "付款成功", "已支付", "已付款", "订单已支付", "订单支付成功", "已完成支付", "支付完成", "付款完成",
            "成功付款", "订单付款成功", "已成功付款", "买家已付款"
    };

    private static final String[] AMOUNT_BAD_PREFIX = {
            "余额", "优惠", "立减", "折扣", "积分", "红包", "额度", "满", "省", "返现", "待还", "可用", "剩余", "抵扣", "券", "原价", "已减"
    };

    private static final Pattern PAY_TO = Pattern.compile("向\\s*([^\\s，,。;；\\n]{1,24}?)\\s*(?:付款|支付)");
    private static final Pattern PAY_AT = Pattern.compile("在\\s*([^\\s，,。;；\\n]{1,24}?)\\s*(?:消费|付款|支付)");
    private static final Pattern PAY_TO_ALT = Pattern.compile("付款给\\s*([^\\s，,。;；\\n]{1,24})");
    // 对外个人转账：只认“发起/已向某人转账/转账给某人/转账成功”等支出方向，收款方向已在排除词中拦截。
    private static final Pattern TRANSFER_INITIATED = Pattern.compile("你?发起了一笔转账");
    private static final Pattern TRANSFER_TO_NAME = Pattern.compile("(?:向|给)\\s*([^\\s，,。;；\\n¥￥]{1,24}?)\\s*转账");
    private static final Pattern TRANSFER_TO_ALT = Pattern.compile("(?:转账给|转给)\\s*([^\\s，,。;；\\n¥￥]{1,24})");
    private static final Pattern TRANSFER_TARGET_LABEL = Pattern.compile("(?:转账对象|对方|好友|收款方)\\s*[:：]?\\s*([^\\s，,。;；\\n¥￥]{1,24})");
    private static final Pattern MERCHANT_LABEL = Pattern.compile(
            "(?:交易对象|收款方|商户名称|商户|商家名称|商家|商品名称|商品说明|商品|店铺名称|店铺)\\s*[:：]?\\s*([^\\s，,。;；\\n]{1,30})");
    private static final Pattern PLATFORM_MERCHANT = Pattern.compile("([\\u4e00-\\u9fa5A-Za-z0-9]{1,12}平台商户)");
    private static final Pattern METHOD_LABEL = Pattern.compile("(?:支付方式|付款方式)\\s*[:：]?\\s*([^\\s，,。;；\\n]{1,24})");
    private static final Pattern WALLET_RECHARGE = Pattern.compile("(?:余额|零钱|账户|加油卡|公交卡|饭卡).{0,4}充值|充值.{0,2}(?:到零钱|到余额|零钱)");
    private static final Pattern USE_PAY = Pattern.compile("使用.{0,12}支付");

    private static final Pattern LABELED_CURRENCY = Pattern.compile(
            "(?:已支付|支付成功|付款成功|支付金额|付款金额|消费金额|交易金额|结算金额|实付|扣款|支出|付款|支付)[^¥￥0-9]{0,10}(?:¥|￥|RMB|CNY)\\s*([0-9]+(?:\\.[0-9]{1,2})?)",
            Pattern.CASE_INSENSITIVE);
    private static final Pattern LABELED_YUAN = Pattern.compile(
            "(?:已支付|支付成功|付款成功|支付金额|付款金额|消费金额|交易金额|结算金额|实付|扣款|支出|付款|支付)[^0-9¥￥]{0,10}([0-9]+(?:\\.[0-9]{1,2})?)\\s*元",
            Pattern.CASE_INSENSITIVE);
    private static final Pattern CURRENCY_AMOUNT = Pattern.compile(
            "(?:¥|￥|RMB|CNY)\\s*([0-9]+(?:\\.[0-9]{1,2})?)", Pattern.CASE_INSENSITIVE);
    private static final Pattern YUAN_AMOUNT = Pattern.compile("([0-9]+(?:\\.[0-9]{1,2})?)\\s*元");

    private static final String[] GENERIC_TITLES = {
            "微信", "微信支付", "微信支付凭证", "服务通知", "支付通知", "支付助手", "微信团队", "通知",
            "支付成功", "付款成功", "交易成功", "交易提醒", "支付完成", "付款完成",
            "支付宝", "支付宝交易提醒", "云闪付", "银联", "银联云闪付", "交易通知",
            "京东", "京东金融", "京东支付",
            "淘宝", "淘宝网", "淘宝闪购", "淘宝闪购-点外卖更优惠", "饿了么", "饿了么-淘宝闪购"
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
                    "数码", "电器", "服饰", "鞋", "包", "美妆", "护肤", "个护", "日用品", "百货", "商场", "购物", "闪购"}
    };

    public static boolean isSupportedPackage(String pkg) {
        if (pkg == null) return false;
        return PKG_WECHAT.equals(pkg) || PKG_ALIPAY.equals(pkg) || PKG_UNIONPAY.equals(pkg)
                || PKG_JD.equals(pkg) || PKG_JD_FINANCE.equals(pkg)
                || PKG_TAOBAO.equals(pkg) || PKG_ELE.equals(pkg);
    }

    public static boolean isPaymentSourcePackage(String pkg) {
        return PKG_WECHAT.equals(pkg) || PKG_ALIPAY.equals(pkg) || PKG_UNIONPAY.equals(pkg);
    }

    public static boolean isShoppingSourcePackage(String pkg) {
        return PKG_JD.equals(pkg) || PKG_JD_FINANCE.equals(pkg) || PKG_TAOBAO.equals(pkg) || PKG_ELE.equals(pkg);
    }

    /** 跨应用重复判断：同一笔付款可能同时触发支付渠道（微信/支付宝/云闪付）与购物 App（京东/淘宝/闪购）。 */
    public static boolean isCrossSourceDuplicate(String newPkg, String newRaw, String oldPkg, String oldRaw,
                                                 long newAmountCents, long oldAmountCents, long diffMs) {
        if (newAmountCents <= 0 || newAmountCents != oldAmountCents) return false;
        if (newPkg == null || oldPkg == null || newPkg.equals(oldPkg)) return false;
        if (diffMs < 0 || diffMs > 45_000L) return false;
        boolean newShopping = isShoppingSourcePackage(newPkg);
        boolean oldShopping = isShoppingSourcePackage(oldPkg);
        if (newShopping && oldShopping) {
            // 京东 App 与京东金融可能对同一笔白条/京东支付同时推送；淘宝主站与闪购 App 属不同下单入口，不合并
            boolean sameJdFamily = (PKG_JD.equals(newPkg) || PKG_JD_FINANCE.equals(newPkg))
                    && (PKG_JD.equals(oldPkg) || PKG_JD_FINANCE.equals(oldPkg));
            if (!sameJdFamily) return false;
        }
        if (diffMs <= 20_000L) return true;
        return mentionsSource(newRaw, oldPkg) || mentionsSource(oldRaw, newPkg);
    }

    private static boolean mentionsSource(String raw, String pkg) {
        if (raw == null) return false;
        if (PKG_JD.equals(pkg) || PKG_JD_FINANCE.equals(pkg)) return containsAny(raw, new String[]{"京东", "白条"});
        if (PKG_TAOBAO.equals(pkg)) return containsAny(raw, new String[]{"淘宝", "天猫", "阿里巴巴", "淘特"});
        if (PKG_ELE.equals(pkg)) return containsAny(raw, new String[]{"闪购", "淘宝闪购", "饿了么"});
        if (PKG_WECHAT.equals(pkg)) return containsAny(raw, new String[]{"微信", "财付通", "零钱"});
        if (PKG_ALIPAY.equals(pkg)) return containsAny(raw, new String[]{"支付宝", "花呗", "余额宝"});
        if (PKG_UNIONPAY.equals(pkg)) return containsAny(raw, new String[]{"云闪付", "银联", "闪付"});
        return false;
    }

    public static Parsed parse(String packageName, String title, String text, String bigText, String lines, String channelId) {
        Parsed p = new Parsed();
        String pkg = safe(packageName);
        p.packageName = pkg;
        String t = safe(title);
        String raw = joinDistinct(title, text, bigText, lines);
        p.raw = raw;
        if (raw.isEmpty()) {
            p.reason = "空通知";
            return p;
        }
        if (!isSupportedPackage(pkg)) {
            p.reason = "不支持的来源";
            return p;
        }

        boolean wechat = PKG_WECHAT.equals(pkg);
        boolean alipay = PKG_ALIPAY.equals(pkg);
        boolean unionpay = PKG_UNIONPAY.equals(pkg);
        boolean jd = PKG_JD.equals(pkg) || PKG_JD_FINANCE.equals(pkg);
        boolean taobao = PKG_TAOBAO.equals(pkg);
        boolean ele = PKG_ELE.equals(pkg);
        boolean shopping = jd || taobao || ele;

        String sourceName;
        String defaultMerchant;
        String defaultCategory;
        String defaultAccount;
        if (wechat) {
            sourceName = "微信支付";
            defaultMerchant = "微信支付";
            defaultCategory = "其他支出";
            defaultAccount = "零钱通";
        } else if (alipay) {
            sourceName = "支付宝";
            defaultMerchant = "支付宝";
            defaultCategory = "其他支出";
            defaultAccount = "未指定";
        } else if (unionpay) {
            sourceName = "云闪付";
            defaultMerchant = "云闪付";
            defaultCategory = "其他支出";
            defaultAccount = "未指定";
        } else if (jd) {
            sourceName = "京东";
            defaultMerchant = "京东";
            defaultCategory = "购物";
            defaultAccount = "未指定";
        } else if (ele) {
            sourceName = "淘宝闪购";
            defaultMerchant = "淘宝闪购";
            defaultCategory = "餐饮";
            defaultAccount = "未指定";
        } else {
            boolean shangou = raw.contains("闪购") || raw.contains("淘宝闪购") || raw.contains("饿了么") || raw.contains("小时达");
            sourceName = shangou ? "淘宝闪购" : "淘宝";
            defaultMerchant = sourceName;
            defaultCategory = shangou ? "餐饮" : "购物";
            defaultAccount = "未指定";
        }
        p.sourceName = sourceName;

        String normalized = normalizeWidth(raw);
        p.reason = "";

        String excluded = firstContained(normalized, COMMON_EXCLUDE);
        if (excluded == null) excluded = firstContained(normalized, PROMO_EXCLUDE);
        if (excluded == null && shopping) excluded = firstContained(normalized, SHOPPING_EXCLUDE);
        if (excluded == null && WALLET_RECHARGE.matcher(normalized).find()) excluded = "钱包充值";
        if (excluded != null) {
            p.reason = "排除词:" + excluded;
            return p;
        }

        if (wechat) {
            String ch = safe(channelId).toLowerCase(Locale.ROOT);
            boolean wechatNotice = normalized.contains("微信支付") || t.contains("微信支付") || t.contains("支付凭证")
                    || normalized.contains("微信支付凭证") || t.contains("服务通知") || ch.contains("wxpay") || ch.contains("wechatpay")
                    || t.startsWith("已支付") || t.startsWith("支付成功") || t.startsWith("付款成功")
                    || t.startsWith("付款金额") || t.startsWith("支付金额")
                    || normalized.contains("使用零钱通支付") || (normalized.contains("收单机构") && normalized.contains("财付通"))
                    || normalized.contains("你发起了一笔转账");
            // 仅处理能确认是微信支付通知（或微信转账卡片通知）的文本，避免把普通聊天里“已支付¥10”误当交易
            if (!wechatNotice) {
                p.reason = "非微信支付通知";
                return p;
            }
        }

        boolean outgoingTransfer = isPaymentSourcePackage(pkg) && hasOutgoingTransferCue(normalized);
        boolean hasPayTo = PAY_TO.matcher(normalized).find();
        boolean hasPayAt = PAY_AT.matcher(normalized).find();
        boolean hasPayToAlt = PAY_TO_ALT.matcher(normalized).find();
        boolean cue;
        if (shopping) {
            cue = containsAny(normalized, SHOPPING_CUES);
        } else {
            cue = outgoingTransfer || hasPayTo || hasPayAt || hasPayToAlt || containsAny(normalized, EXPENSE_CUES)
                    || USE_PAY.matcher(normalized).find() || normalized.contains("收款方") || normalized.contains("商户");
        }
        if (!cue) {
            p.reason = "未识别到支付动词";
            return p;
        }

        long cents = parseAmountCents(normalized);
        if (cents <= 0) {
            p.reason = "未识别到金额";
            return p;
        }

        String defaultTransferMerchant = "微信支付".equals(sourceName) ? "微信转账" : sourceName + "转账";
        String merchant = outgoingTransfer
                ? extractTransferMerchant(normalized, t, defaultTransferMerchant)
                : extractMerchant(normalized, t, defaultMerchant);
        String method = extractMethod(normalized);
        String accountName = resolveAccount(normalized, method, sourceName, defaultAccount);
        String category;
        if (outgoingTransfer) {
            category = "资金往来";
        } else {
            String categoryInput = merchant + " " + normalized;
            if (shopping) {
                categoryInput = categoryInput.replace("淘宝闪购", " ").replace("淘宝", " ").replace("饿了么", " ")
                        .replace("闪购", " ").replace("京东金融", " ").replace("京东", " ");
            }
            category = classifyCategory(categoryInput, defaultCategory);
        }

        p.payment = true;
        p.expense = true;
        p.amountCents = cents;
        p.merchant = merchant;
        p.note = merchant.isEmpty() ? defaultMerchant : merchant;
        p.accountName = accountName;
        p.categoryName = category;
        p.reason = outgoingTransfer ? "转账通知" : "支付通知";
        return p;
    }

    private static boolean hasOutgoingTransferCue(String normalized) {
        if (normalized == null || normalized.isEmpty()) return false;
        return TRANSFER_INITIATED.matcher(normalized).find()
                || TRANSFER_TO_NAME.matcher(normalized).find()
                || TRANSFER_TO_ALT.matcher(normalized).find()
                || normalized.contains("转账成功")
                || normalized.contains("成功转账")
                || normalized.contains("已转账");
    }

    private static String extractTransferMerchant(String normalized, String title, String fallback) {
        Matcher label = TRANSFER_TARGET_LABEL.matcher(normalized);
        if (label.find()) {
            String m = cleanMerchant(label.group(1));
            if (m != null) return m;
        }
        Matcher to = TRANSFER_TO_NAME.matcher(normalized);
        if (to.find()) {
            String m = cleanMerchant(to.group(1));
            if (m != null) return m;
        }
        Matcher alt = TRANSFER_TO_ALT.matcher(normalized);
        if (alt.find()) {
            String m = cleanMerchant(alt.group(1));
            if (m != null) return m;
        }
        if (!title.isEmpty() && !isGenericTitle(title)) {
            String m = cleanMerchant(title);
            if (m != null) return m;
        }
        return fallback;
    }

    public static Parsed parseWechat(String title, String text, String bigText, String lines, String channelId) {
        return parse(PKG_WECHAT, title, text, bigText, lines, channelId);
    }

    public static Parsed parseAlipay(String title, String text, String bigText, String lines, String channelId) {
        return parse(PKG_ALIPAY, title, text, bigText, lines, channelId);
    }

    public static Parsed parseUnionpay(String title, String text, String bigText, String lines, String channelId) {
        return parse(PKG_UNIONPAY, title, text, bigText, lines, channelId);
    }

    public static Parsed parseJd(String title, String text, String bigText, String lines, String channelId) {
        return parse(PKG_JD, title, text, bigText, lines, channelId);
    }

    public static Parsed parseTaobao(String title, String text, String bigText, String lines, String channelId) {
        return parse(PKG_TAOBAO, title, text, bigText, lines, channelId);
    }

    public static Parsed parseTaobaoShangou(String title, String text, String bigText, String lines, String channelId) {
        return parse(PKG_ELE, title, text, bigText, lines, channelId);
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

    private static String extractMerchant(String normalized, String title, String defaultMerchant) {
        Matcher platform = PLATFORM_MERCHANT.matcher(normalized);
        if (platform.find()) {
            String m = cleanMerchant(platform.group(1));
            if (m != null) return m;
        }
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
        return defaultMerchant;
    }

    private static String extractMethod(String normalized) {
        Matcher m = METHOD_LABEL.matcher(normalized);
        if (m.find()) return m.group(1);
        return "";
    }

    private static String resolveAccount(String normalized, String method, String sourceName, String defaultAccount) {
        String hay = normalized + " " + (method == null ? "" : method);
        if (hay.contains("建设银行")) return "建设银行";
        if (hay.contains("工商银行")) return "工商银行";
        if (hay.contains("定期存款")) return "定期存款";
        if ("微信支付".equals(sourceName)) {
            if (hay.contains("零钱") || hay.contains("财付通") || hay.contains("微信支付")) return "零钱通";
            return defaultAccount;
        }
        if (isShoppingSourceName(sourceName)) {
            if (hay.contains("微信支付") || hay.contains("财付通") || hay.contains("零钱通") || hay.contains("零钱支付")) return "零钱通";
        }
        return defaultAccount;
    }

    private static boolean isShoppingSourceName(String sourceName) {
        return "京东".equals(sourceName) || "淘宝".equals(sourceName) || "淘宝闪购".equals(sourceName);
    }

    private static String cleanMerchant(String raw) {
        if (raw == null) return null;
        String m = raw.trim().replaceAll("^[\\s:：,，.。;；\\-—_]+", "").replaceAll("[\\s:：,，.。;；\\-—_]+$", "");
        if (m.isEmpty()) return null;
        if (m.length() > 24) m = m.substring(0, 24);
        if (isGenericTitle(m)) return null;
        if (m.matches("^[0-9.¥￥]+$")) return null;
        if (m.contains("¥") || m.contains("￥")) return null;
        if (containsAny(m, new String[]{"支付成功", "付款成功", "已支付", "已付款", "交易提醒", "付款金额", "支付金额"})) return null;
        return m;
    }

    private static boolean isGenericTitle(String value) {
        String s = value.trim();
        for (String g : GENERIC_TITLES) {
            if (s.equals(g)) return true;
        }
        return s.contains("条新消息") || s.matches("^\\[?\\d+条.*") || s.contains("点外卖更优惠");
    }

    private static String classifyCategory(String text, String defaultCategory) {
        String s = text.toLowerCase(Locale.ROOT);
        for (String[] row : CATEGORY_KEYWORDS) {
            for (int i = 1; i < row.length; i++) {
                if (s.contains(row[i].toLowerCase(Locale.ROOT))) return row[0];
            }
        }
        return defaultCategory;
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
