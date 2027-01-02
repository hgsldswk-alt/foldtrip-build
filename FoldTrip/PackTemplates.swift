import Foundation

struct PackTemplate: Identifiable {
    let title: String
    let symbol: String
    let items: [String]
    var id: String { title }
}

enum PackTemplates {
    static let all = [
        PackTemplate(title: tr("国内一晚"), symbol: "suitcase.fill", items: [
            tr("身份证"), tr("手机"), tr("充电器"), tr("换洗衣物"), tr("睡衣"),
            tr("牙刷"), tr("折叠伞"), tr("常用药"), tr("钥匙"), tr("钱包")
        ]),
        PackTemplate(title: tr("海外"), symbol: "globe.asia.australia.fill", items: [
            tr("护照"), tr("签证"), tr("机票行程单"), tr("酒店订单"), tr("旅行保险单"),
            tr("转换插头"), tr("当地货币"), tr("信用卡"), tr("上网卡"), tr("证件复印件")
        ]),
        PackTemplate(title: tr("温泉"), symbol: "water.waves", items: [
            tr("浴巾"), tr("小毛巾"), tr("洗浴篮"), tr("防水袋"), tr("洗发水"),
            tr("护发素"), tr("保湿霜"), tr("发圈"), tr("换洗内衣"), tr("水瓶")
        ]),
        PackTemplate(title: tr("演唱会远征"), symbol: "music.mic", items: [
            tr("演唱会门票"), tr("会员证"), tr("应援灯"), tr("备用电池"), tr("双筒望远镜"),
            tr("应援扇"), tr("充电宝"), tr("耳塞"), tr("周边收纳袋"), tr("雨衣")
        ]),
        PackTemplate(title: tr("圣地巡礼"), symbol: "camera.fill", items: [
            tr("取景地清单"), tr("场景参考图"), tr("离线地图"), tr("交通卡"), tr("相机"),
            tr("存储卡"), tr("镜头布"), tr("集章本"), tr("签字笔"), tr("舒适的鞋")
        ]),
        PackTemplate(title: tr("露营"), symbol: "tent.fill", items: [
            tr("帐篷"), tr("地钉"), tr("睡袋"), tr("防潮垫"), tr("头灯"),
            tr("炊具"), tr("饮用水"), tr("驱蚊液"), tr("急救包"), tr("垃圾袋")
        ]),
        PackTemplate(title: tr("带娃"), symbol: "figure.and.child.holdinghands", items: [
            tr("纸尿裤"), tr("湿巾"), tr("奶瓶"), tr("奶粉"), tr("围兜"),
            tr("儿童餐具"), tr("安抚玩具"), tr("婴儿车"), tr("遮阳帽"), tr("备用童装")
        ]),
        PackTemplate(title: tr("出差"), symbol: "briefcase.fill", items: [
            tr("笔记本电脑"), tr("电脑电源"), tr("会议资料"), tr("名片"), tr("工牌"),
            tr("正装"), tr("皮鞋"), tr("耳机"), tr("转接线"), tr("票据袋")
        ])
    ]

    static var sample: [PackItem] {
        let names = Array(all[0].items.prefix(4)) + Array(all[4].items[3...6])
        return names.enumerated().map { index, name in PackItem(title: name, checked: index < 5) }
    }

    static func adding(_ names: [String], to existing: [PackItem]) -> [PackItem] {
        var seen = Set(existing.map { $0.title.lowercased() })
        var items = existing
        for name in names {
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty && seen.insert(clean.lowercased()).inserted {
                items.append(PackItem(title: clean))
            }
        }
        return items
    }
}
