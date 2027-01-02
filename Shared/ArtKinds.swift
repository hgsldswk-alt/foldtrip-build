import Foundation

enum SceneArt: String, Codable, CaseIterable, Hashable {
    case kyoto, coast, alpine

    var label: String {
        switch self {
        case .kyoto: return tr("樱花电车")
        case .coast: return tr("海边灯塔")
        case .alpine: return tr("雪山小屋")
        }
    }
}

enum StickerKind: String, Codable, CaseIterable, Hashable {
    case suitcase, train, onsen, camera, ramen, fireworks, plane, ferry
    case bus, car, bike, balloon, passport, ticket, map, pin
    case postcard, letter, instant, notebook, onigiri, sushi, dango, coffee
    case soda, cone, melon, pudding, torii, lantern, fan, sakura
    case chime, pagoda, cat, charm, peak, tent, campfire, pine
    case sun, moon, lighthouse, compass, umbrella, boot, hat, pack
    case tape, gridTape, flowerTape, goldTape

    var isTape: Bool {
        switch self {
        case .tape, .gridTape, .flowerTape, .goldTape: return true
        default: return false
        }
    }

    var label: String {
        switch self {
        case .suitcase: return tr("行李箱")
        case .train: return tr("电车")
        case .onsen: return tr("温泉")
        case .camera: return tr("相机")
        case .ramen: return tr("拉面")
        case .fireworks: return tr("烟花")
        case .plane: return tr("客机")
        case .ferry: return tr("渡轮")
        case .bus: return tr("巴士")
        case .car: return tr("小汽车")
        case .bike: return tr("自行车")
        case .balloon: return tr("热气球")
        case .passport: return tr("护照本")
        case .ticket: return tr("车票")
        case .map: return tr("折叠地图")
        case .pin: return tr("定位钉")
        case .postcard: return tr("明信片")
        case .letter: return tr("信笺")
        case .instant: return tr("拍立得")
        case .notebook: return tr("手账本")
        case .onigiri: return tr("饭团")
        case .sushi: return tr("寿司")
        case .dango: return tr("三色团子")
        case .coffee: return tr("手冲咖啡")
        case .soda: return tr("波子汽水")
        case .cone: return tr("甜筒")
        case .melon: return tr("西瓜")
        case .pudding: return tr("焦糖布丁")
        case .torii: return tr("鸟居")
        case .lantern: return tr("纸灯笼")
        case .fan: return tr("折扇")
        case .sakura: return tr("樱花")
        case .chime: return tr("风铃")
        case .pagoda: return tr("五重塔")
        case .cat: return tr("招财猫")
        case .charm: return tr("御守")
        case .peak: return tr("雪山")
        case .tent: return tr("帐篷")
        case .campfire: return tr("篝火")
        case .pine: return tr("松树")
        case .sun: return tr("太阳")
        case .moon: return tr("月牙")
        case .lighthouse: return tr("灯塔")
        case .compass: return tr("指南针")
        case .umbrella: return tr("雨伞")
        case .boot: return tr("登山靴")
        case .hat: return tr("草帽")
        case .pack: return tr("双肩包")
        case .tape: return tr("邮戳红斜纹胶带")
        case .gridTape: return tr("旅行蓝方格胶带")
        case .flowerTape: return tr("樱花和纸胶带")
        case .goldTape: return tr("蜜黄波点胶带")
        }
    }
}
