extends RefCounted
## 卡面上的图标。每个图标是 24×24 格子里的几笔，线宽 2，只有一个颜色；按需要的像素大小现画成图，所以放大缩小都清楚。
## 加一种卡：在 ART 里画一个和卡的种类同名的图标。两种卡不能共用一个图标，也不能长得太像，tests/test_look.gd 会查。
## SAME 只给卡面上的小项借用。

const UI = preload("res://ui/ui.gd")

const F := " fill='#fff'"
const ART := {
	# ---- 调查 ----
	"agent": "<path d='M2 10.5h20M6 10l1.5-6.5h9L18 10M10.5 15.5h3'/><circle cx='7.5' cy='16.5' r='3'/><circle cx='16.5' cy='16.5' r='3'/>",
	"office": "<path d='M2 12c3-5 6-7.5 10-7.5S19 7 22 12c-3 5-6 7.5-10 7.5S5 17 2 12z'/><circle cx='12' cy='12' r='3'/>",
	"person": "<circle cx='12' cy='7.5' r='4.5'/><path d='M3.5 21c0-5 3.5-8 8.5-8s8.5 3 8.5 8'/>",
	"org": "<path d='M4 21V3h10v18M14 9h6v12M2 21h20M8 7.5h2M8 12h2M8 16.5h2'/>",
	"place": "<path d='M12 22c5-6 7.5-9.5 7.5-12.5a7.5 7.5 0 0 0-15 0C4.5 12.5 7 16 12 22z'/><circle cx='12' cy='9.5' r='2.5'/>",
	"slot": "<path d='M7.5 8a4.5 4.5 0 1 1 6.3 4.1C12.5 12.7 12 13.5 12 15.5M12 20v.5'/>",
	"case": "<path d='M9 5H5v16h14V5h-4M9 3h6v4H9zM9 12h6M9 16.5h4'/>",
	"cash": "<rect x='2' y='6' width='20' height='12'/><circle cx='12' cy='12' r='2.5'/><path d='M5.5 12h.5M18 12h.5'/>",
	# ---- 资源、情报、权利、资产 ----
	"supplies": "<path d='M3 8l9-5 9 5v9l-9 5-9-5zM3 8l9 5 9-5M12 13v9'/>",
	"recipe": "<path d='M8 3.500l4.500 2.600v5.200L8 13.900l-4.500-2.600V6.100zM12.500 11.300l4.500 2.600v4.600M17 13.900l3.500-2'/><circle cx='17' cy='20' r='1.500'/>",
	"sniper": "<path d='M1.500 14h21M6 14v3L2 19v-5M10 14l-1 5M8 9.500h8v2.500H8zM10 12v2M14 12v2M6.500 8.500v4.500M17.500 8.500v4.500'/>",
	"molotov": "<path d='M8 21.500h8V14l-2.500-3.500V7.500h-3v3L8 14zM8 17h8M12 5c-2-1-.8-2.800.5-3.500.2 1.300 1.700 1.800 1 3.500'/>",
	"keycard": "<path d='M3 8l12-5 6 13.500-12 5zM7.500 9.500l3-1.200M14.500 13l3.500-1.500'/>",
	"report": "<path d='M18 9V7.500L13.500 3H4v18h6M7.500 8h4M7.500 12h3'/><circle cx='15.500' cy='15.500' r='3.500'/><path d='M18 18l3.500 3.500'/>",
	"pinhole": "<path d='M3 8h11v11H3zM14 11h4v5h-4zM18 13.500h3.500M6 8V5h5v3'/><circle cx='8.500' cy='13.500' r='2.200' fill='#fff'/>",
	"ransom": "<path d='M4 4h16v12H4zM1.500 20.500h21M9 9.500h6V13H9zM10.300 9.500V8.300a1.700 1.700 0 0 1 3.400 0v1.200'/>",
	"cipher": "<path d='M5 5h14v14H5zM8.500 2.500V5M15.500 2.500V5M8.500 19v2.500M15.500 19v2.500M2.500 12H5M19 12h2.500'/><path d='M9 11.500h6v4H9z' fill='#fff'/><path d='M10.300 11.500v-1.700a1.700 1.700 0 0 1 3.400 0v1.700'/>",
	"bomb": "<path d='M5 9h4.500v12.500H5zM9.500 9H14v12.500H9.500zM14 9h4.500v12.500H14zM3 15h17.500M12 9V6c0-2 3-1 3-3.500'/>",
	"gas": "<path d='M2.500 14h9v6.500h-9zM11.500 15.500h2.500V19h-2.500zM5 14v-2.500h4M16 11.500a3 3 0 0 1 5.500 1 2.500 2.500 0 0 1-2 4M12.500 8a3.500 3.500 0 0 1 6.500-1.500'/>",
	"modular": "<path d='M2.500 7H14v4h-4l-1 3H7l-1 6H3l1-9H2.500zM17 4h4.500v4.500H17zM17 11.500h4.500V16H17zM11.500 17H16v4h-4.500z'/>",
	"breaker": "<path d='M9 15H3V5h18v10h-3M3 8.500h18M14.500 11l-4 5h4.500l-3.500 5.500'/>",
	"fakecash": "<path d='M6 8V4.500h16v10h-3.500M2 8h16.500v11.500H2zM7.500 11l5.500 5.500M13 11l-5.500 5.500'/>",
	"offshore": "<path d='M11 19c1-3 1.500-6 1-9M12 10c-1-3.500-5-4.500-8-2M12 10c-3-.5-5 1-5.500 4M12 10c1-3.500 5-4.500 8-2M12 10c3-.5 5 1 5.500 4M2.500 21.500c3-3.500 16-3.500 19 0z'/>",
	"org.defense": "<path d='M4.500 14h15l2 3-2.500 3.500H5L2.500 17zM7 14V9.500h7V14M14 11.500h8M7 17.200h.01M12 17.200h.01M17 17.200h.01'/>",
	"place.assembly": "<path d='M2.500 21.500h11M4.500 21.500v-4h6v4M7.500 17.500L5 10l8-6.500 4.500 4.500M17.500 8v3M14.500 14.500V11h6v3.500'/>",
	"place.fuel": "<path d='M5 8l3-4.500h11v18H5zM11 3.500V7M8.500 11.500l7 6.500M15.500 11.500l-7 6.500'/>",
	"warhead": "<path d='M8 21.500V10c0-3.500 2-6 4-7.500 2 1.500 4 4 4 7.500v11.500zM8 12h8M4.500 21.500L8 17.500M19.500 21.500L16 17.500'/>",
	"blueprint": "<path d='M12 2v4M12 6L5 21.500M12 6l7 15.500M8 15c2.500 1.500 5.500 1.500 8 0'/>",
	"wafer": "<circle cx='12' cy='12' r='9.500'/><path d='M8.500 3.500v17M15.500 3.500v17M3.500 8.500h17M3.500 15.500h17'/>",
	"firmware": "<path d='M5 2.500h10l4 4v15H5zM8.500 21.500V13h7v8.500M9 2.500V7h5V2.500'/>",
	"parts": "<path d='M12 2.5l8.2 4.75v9.5L12 21.5l-8.2-4.75v-9.5z'/><circle cx='12' cy='12' r='3.5'/>",
	"meds": "<path d='M4.2 12.7l8.5-8.5a5 5 0 0 1 7.1 7.1l-8.5 8.5a5 5 0 0 1-7.1-7.1zM8.5 8.5l7 7'/>",
	"data": "<rect x='6' y='6' width='12' height='12'/><path d='M9 2v4M15 2v4M9 18v4M15 18v4M2 9h4M2 15h4M18 9h4M18 15h4'/>",
	"intel": "<path d='M5 3h9l5 5v13H5zM9 12h6M9 16.5h6'/>",
	"dossier": "<path d='M2.5 5h7l2 3h10v12h-19zM2.5 12h19'/>",
	"sample": "<path d='M8.5 3h7M10 3v6.5L4 20.5h16L14 9.5V3M7.5 15h9'/>",
	"account": "<path d='M2.5 9L12 3l9.5 6zM5 9v8.5M9.7 9v8.5M14.3 9v8.5M19 9v8.5M2 21h20'/>",
	"seal": "<path d='M12 2.5l8 3v6c0 5-3.5 8-8 10-4.5-2-8-5-8-10v-6zM8.5 12l2.5 2.5 4.5-5'/>",
	"patrol": "<path d='M2 16.5v-4l3-1 2.5-4.5h8L18.5 11l3.5 1.5v4zM10 7V4h4v3M5 11.5h13.5'/><circle cx='7' cy='17.5' r='2.2'/><circle cx='17' cy='17.5' r='2.2'/>",
	"photos": "<path d='M6.5 6.5V3h15v13H18M2.5 6.5H18V21H2.5zM5 18l3.5-5 2.5 3 2-2.5 2.5 4.5'/><circle cx='13.5' cy='10' r='1.3'/>",
	"inspector": "<path d='M3 3h18v18H3zM12 6c.5 3 4 4.5 4 8a4 4 0 0 1-8 0c0-1.8 1-2.8 1.8-3.8.4 1 .9 1.4 1.4 1.6C11 10 11 8 12 6z'/>",
	"courier": "<path d='M8 3L2.5 6v5H6v10h12V11h3.5V6L16 3c-1 2.6-7 2.6-8 0zM12 5v16M14.5 12h2'/>",
	# ---- 装备、教范 ----
	"sidearm": "<path d='M2.5 6h19v5h-10l-1 3.5H8.5L7 20.5H3.5l1.5-9.5H2.5z'/>",
	"rifle": "<path d='M1.5 9h14v4.5H8L6.5 18h-3l1-4.5h-3zM15.5 11H23M11.5 13.5V19'/>",
	"vest": "<path d='M7 3l2 4h6l2-4 3.5 2v5L18 11.5V21H6v-9.5L3.5 10V5zM12 12v5'/>",
	"plate": "<path d='M12 2.5l8 3v6c0 5-3.5 8-8 10-4.5-2-8-5-8-10v-6z'" + F + "/>",
	"terminal": "<path d='M4 4h16v12H4zM1.5 20.5h21M8 8l2.5 2L8 12M13 12h3'/>",
	"lockset": "<circle cx='7.5' cy='16.5' r='4.5'/><path d='M10.7 13.3L20.5 3.5M15.5 8.5l3.5 3.5'/>",
	"jammer": "<path d='M2 9.5a14 14 0 0 1 20 0M5.5 13.5a9 9 0 0 1 13 0M9 17a4.3 4.3 0 0 1 6 0M12 20.7v.3M4 2.5l16 19'/>",
	"suit": "<path d='M10 9.5L2.5 5v14L10 14.5M14 9.5L21.5 5v14L14 14.5M10 9h4v6h-4z'/>",
	"medkit": "<path d='M2.5 7h19v13.5h-19zM8.5 7V3.5h7V7M12 10.5v6.5M8.75 13.75h6.5'/>",
	"drone": "<circle cx='5' cy='5' r='3'/><circle cx='19' cy='5' r='3'/><circle cx='5' cy='19' r='3'/><circle cx='19' cy='19' r='3'/><path d='M7.2 7.2l9.6 9.6M16.8 7.2l-9.6 9.6'/>",
	"flashbang": "<path d='M12 2v5.5M12 16.5V22M2 12h5.5M16.5 12H22M5 5l3.7 3.7M15.3 15.3L19 19M19 5l-3.7 3.7M8.7 15.3L5 19'/>",
	"sedative": "<path d='M8 2.5h8V6H8zM9 6c0 2.5-3 2-3 5v10.5h12V11c0-3-3-2.5-3-5M9.5 12.5h5l-5 5.5h5'/>",
	"anchor_band": "<circle cx='12' cy='5' r='2.5'/><path d='M12 7.5V21M7.5 11h9M3.5 13.5c0 4.5 3.7 7.5 8.5 7.5s8.5-3 8.5-7.5'/>",
	"manual": "<path d='M12 6C10 4 6.5 4 2.5 4v14.5c4 0 7.5 0 9.5 2 2-2 5.5-2 9.5-2V4C17.5 4 14 4 12 6zM12 6v14'/>",
	# ---- 消耗品、中间品、交易品 ----
	"ammo": "<path d='M4.5 21V11c0-3 1-5.5 2-7 1 1.5 2 4 2 7v10zM10 21V11c0-3 1-5.5 2-7 1 1.5 2 4 2 7v10zM15.5 21V11c0-3 1-5.5 2-7 1 1.5 2 4 2 7v10zM4.5 17h4M10 17h4M15.5 17h4'/>",
	"stim": "<circle cx='8' cy='8.5' r='5'/><path d='M4.5 5l7 7'/><circle cx='16' cy='15.5' r='5'/><path d='M12.5 12l7 7'/>",
	"primer": "<path d='M8.5 16.8a7 7 0 1 1 7 0zM9 20.8h6M12 16.8V12M9.8 9.8L12 12l2.2-2.2'/>",
	"disguise": "<circle cx='7' cy='9.5' r='4'/><circle cx='17' cy='9.5' r='4'/><path d='M11 9.5h2M6.5 19c2-2.5 4-2.5 5.5 0 1.5-2.5 3.5-2.5 5.5 0'/>",
	"components": "<circle cx='12' cy='12' r='2.5'/><circle cx='12' cy='12' r='6.5'/><path d='M12 2v3.5M12 18.5V22M2 12h3.5M18.5 12H22M4.9 4.9l2.5 2.5M16.6 16.6l2.5 2.5M19.1 4.9l-2.5 2.5M7.4 16.6l-2.5 2.5'/>",
	"papers": "<rect x='2.5' y='5' width='19' height='14'/><circle cx='8' cy='10.5' r='2.5'/><path d='M13 9h5M13 13h5M5 16h6'/>",
	"burner": "<rect x='7' y='2.5' width='10' height='19'/><path d='M10 5.5h4M11.5 18h1M7 15h10'/>",
	"crate": "<path d='M2.5 4h19v16h-19zM2.5 8.5h19M2.5 15.5h19M6.5 15.5l11-7'/>",
	"gift": "<path d='M3 9h18v4H3zM5 13v8h14v-8M12 9v12M12 9C9 9 7 7.5 7 5.5S10.5 3 12 9c1.5-6 5-5.5 5-3.5S15 9 12 9z'/>",
	"coffee": "<path d='M4 10h12v6a4 4 0 0 1-4 4H8a4 4 0 0 1-4-4zM16 12h2.5a2.5 2.5 0 0 1 0 5H16M7 3v4M10.5 3v4M14 3v4'/>",
	"adrenaline": "<path d='M1.5 12.5h5L9.5 4l5 16 3-7.5h5'/>",
	"briefing": "<path d='M2.5 5.5l6-2.5 7 2.5 6-2.5v15.5l-6 2.5-7-2.5-6 2.5zM8.5 3v15.5M15.5 5.5V21'/>",
	"narcotics": "<path d='M5 8.5h14l-1.5 12h-11zM8 8.5V6a4 4 0 0 1 8 0v2.5M9.5 13l5 4M14.5 13l-5 4'/>",
	"antique": "<path d='M9 3h6M10 3c0 3-4.5 5-4.5 10 0 4.5 3 8 6.5 8s6.5-3.5 6.5-8C18.5 8 14 6 14 3M6 11.5h12'/>",
	"bullion": "<path d='M7.5 4.5h9l2 6h-13zM3.5 13.5h7.5l2 6H1.5zM13.5 13.5H20.5l2 6h-9.5'/>",
	# ---- 新装备 ----
	"suppressor": "<rect x='7' y='8' width='15' height='8'/><path d='M2 12h5M11 8v8M15 8v8M19 8v8'/>",
	"scope": "<path d='M2.5 8.5h4v7h-4zM6.5 10h9v4h-9zM15.5 8h6v8h-6zM9 14v4M13 14v4M7.5 18h7'/>",
	"earpiece": "<path d='M7.5 13a5.5 5.5 0 1 1 10-3c0 3-3.5 3.5-3.5 6.5a3 3 0 0 1-6 0M10.5 10.5a2 2 0 0 1 4 0'/>",
	"toolkit": "<path d='M14.5 3H8C5.5 3 3.8 4.5 3 7.5h5V9.5h6.5zM9 9.5v12h4.5v-12M14.5 4.5H20V8h-5.5'/>",
	"books": "<path d='M5 3h14v18H5zM5 7H2.5M5 12H2.5M5 17H2.5M9 8h6M9 12h6M9 16h3'/>",
	"wild": "<circle cx='12' cy='12' r='3'/><path d='M12 2.500v5M12 16.500v5M2.500 12h5M16.500 12h5M5.300 5.300l3.500 3.500M15.200 15.200l3.500 3.500M18.700 5.300l-3.500 3.500M8.800 15.200l-3.500 3.500'/>",
	"wire": "<rect x='9' y='2.5' width='6' height='11' rx='3'/><path d='M5.5 11a6.5 6.5 0 0 0 13 0M12 17.5V21.5M8 21.5h8'/>",
	"shotgun": "<path d='M8 8h14.5v3.5H8zM8 9.75h14.5M8 8L2 12.5v5l6-6M12 11.5v3.5H9'/>",
	"knife": "<path d='M3.5 20.5l5-5M6.5 13.5l4 4M8.5 15.5L20.5 3.5c.5 5.5-2 10-8 14'/>",
	"radio": "<path d='M3 8h18v12.5H3zM7 8l10-5.5M13 12h5M13 16h5'/><circle cx='8' cy='14.25' r='2.5'/>",
	"labkit": "<path d='M5 3v14.5a3 3 0 0 0 6 0V3M13.5 3v14.5a3 3 0 0 0 6 0V3M3.5 3h9M12 3h9M5 12h6M13.5 8.5h6'/>",
	"smoke": "<path d='M8 10.5h8V21.5H8zM10 10.5V7.5h4v3M4.5 5c1.5-2.5 3.5-2.5 5 0M14.5 5c1.5-2.5 3.5-2.5 5 0'/>",
	# ---- 新设施、事件 ----
	"garage": "<path d='M3 21.5V8l9-5 9 5v13.5M7 21.5v-9.5h10v9.5M7 15.5h10M7 18.5h10'/>",
	"armory": "<path d='M3.5 3L16 15.5M20.5 3L8 15.5M13 18.5l6-6M5 12.5l6 6M16 15.5l5 5M8 15.5l-5 5'/>",
	"press": "<path d='M6 8V3h12v5M3 8h18v9H3zM6 14h12v7.5H6zM9 17.75h6'/>",
	"lounge": "<path d='M5 11V6.5h14V11M2.5 11h4v5h11v-5h4v8h-19zM5 19v2.5M19 19v2.5'/>",
	"vault": "<path d='M3 3h18v17H3zM6.5 20v2M17.5 20v2M18.5 9v5'/><circle cx='10.5' cy='11.5' r='4.5'/><path d='M10.5 7v9M6 11.5h9'/>",
	"incident": "<path d='M4 17.5h16c-2-1.7-2.5-3.5-2.5-7.5a5.5 5.5 0 0 0-11 0c0 4-.5 5.8-2.5 7.5zM10 21h4M12 2v2.5'/>",
	# ---- 热点 ----
	"buzz.crypto": "<path d='M2.5 21.5h19M3 17l5-5 4 3 8.5-10M15 4.5h6v6'/>",
	"buzz.fight": "<path d='M6 21.5h9.5V17H6zM6.5 17v-2.5C4 13 3 10.5 3.5 7.5 4 4.5 6.5 2.5 10 2.5h4c4 0 6.5 2.5 6.5 6.5 0 3.5-2 6-5 8M3.6 9.5H10c2.5 0 2.5 3.5 0 3.5'/>",
	"buzz.wreck": "<path d='M2 20.5c2 0 2-2 4-2s2 2 4 2 2-2 4-2 2 2 4 2 2-2 4-2M4.5 15L2.5 8.5l18.5 5-2.5 2M10.5 10.5l2.5-8 5 6.5-6 2'/>",
	"buzz.hoard": "<path d='M2.5 13h9.5v8.5H2.5zM12 13h9.5v8.5H12zM7.2 4.5h9.6V13H7.2zM7.2 13v3M16.8 13v3M12 4.5v3'/>",
	"buzz.safe": "<path d='M2.5 4H12v16H2.5zM12 4l9.5-2v20L12 20M17 10.5v3.5M5 9h4M5 13h4'/>",
	"buzz.scandal": "<path d='M12 2.2l2.9 6.2 6.8.8-5 4.6 1.3 6.7-6-3.4-6 3.4 1.3-6.7-5-4.6 6.8-.8zM12 9v3'/>",
	"buzz.bounty": "<path d='M8 8.5a4 4 0 0 1 8 0M7 8.5h10V15a5 5 0 0 1-10 0zM12 8.5V20M2.5 5.5L7 9.5M21.5 5.5L17 9.5M2 13.5h5M22 13.5h-5M3 21l4.5-3.5M21 21l-4.5-3.5'/>",
	"buzz.insider": "<path d='M2.5 3h19v12.5H12L6.5 21v-5.5h-4zM12 6v3.5M12 12.4v.1'/>",
	"buzz.debris": "<path d='M8.5 12L12 8.5l3.5 3.5-3.5 3.5zM2 6l4-4 4.5 4.5-4 4zM13.5 17.5l4-4L22 18l-4 4zM15 9l3-3M3 15a6 6 0 0 0 6 6'/>",
	"buzz.relief": "<path d='M2 20.5L12 3.5l10 17zM12 10.5v7M8.5 14h7'/>",
	"buzz.convoy": "<path d='M2 7h12v10H2zM14 10h4.5l3 3.5V17H14zM4.5 17a2 2 0 1 0 4 0M15.5 17a2 2 0 1 0 4 0M5 10.5h6M5 13.5h6'/>",
	"buzz.turf": "<path d='M3 21L10 4M21 21L14 4M6.5 12.5h11M12 2v3M8 21h8M12 15v6'/>",
	"buzz.break": "<path d='M3 3h18v18H3zM8 3v7M12 3v18M16 3v18M8 14v7M5.5 10l5 4'/>",
	# ---- 设施 ----
	"safehouse": "<path d='M2.5 11.5L12 3l9.5 8.5M5 10v11h14V10M10 21v-6h4v6'/>",
	"workshop": "<path d='M20.5 7.5a5.5 5.5 0 0 1-7.5 6.5l-6.5 6.5-3-3L10 11a5.5 5.5 0 0 1 6.5-7.5L13 7l4 4z'/>",
	"analysis": "<path d='M2.5 21h19M6 17v-5M12 17V4M18 17V8.5'/>",
	"infirmary": "<path d='M9 3h6v6h6v6h-6v6H9v-6H3V9h6z'/>",
	"range": "<circle cx='12' cy='12' r='9.5'/><circle cx='12' cy='12' r='5'/><circle cx='12' cy='12' r='1'/>",
	"comms": "<circle cx='12' cy='9' r='1.5'/><path d='M7 4a7 7 0 0 0 0 10M17 4a7 7 0 0 1 0 10M12 11v10.5M8 21.5h8'/>",
	"server": "<path d='M3 3h18v7.5H3zM3 13.5h18V21H3zM7 6.75h.5M7 17.25h.5M12 6.75h5M12 17.25h5'/>",
	"quiet_room": "<path d='M20.5 14.5A9 9 0 1 1 9.5 3.5a7.5 7.5 0 0 0 11 11z'/>",
	"lab": "<path d='M4 21h16M8 3h5v9H8zM13 6.5a7 7 0 0 1 3.5 14M6 16.5h9'/>",
	"depot": "<path d='M8 3h8v8H8zM3 13h8.5v8H3zM12.5 13H21v8h-8.5z'/>",
	"barracks": "<path d='M4 9l8-5.5L20 9M4 15l8-5.5 8 5.5M4 21l8-5.5 8 5.5'/>",
	"desk": "<path d='M3 3v18h18.5M6.5 15.5l4.5-6 4 3.5 5.5-8'/>",
	"shopfront": "<path d='M4.5 3h15L22 9H2zM4 9v12h16V9M9.5 21v-7h5v7'/>",
	"ward": "<path d='M2 4.5v16M2 16.5h20v4M22 16.5V13a3 3 0 0 0-3-3h-8.5v6.5'/><circle cx='6.25' cy='11.5' r='1.75'/>",
	"strongroom": "<path d='M3 3h18v18H3zM3 9h18M3 15h18M12 3v18M7.3 6h.4M16.3 6h.4M7.3 12h.4M16.3 12h.4M7.3 18h.4M16.3 18h.4'/>",
	"plan": "<path d='M7.5 21.5V2.5M4 21.5h7M2.5 7h19M7.5 2.5L19 7M4.5 7v3.5M18 7v5M15.5 12h5v4.5h-5z'/>",
	# ---- 事态 ----
	"offer": "<path d='M3 3h9.5l9 9-9.5 9.5-9-9zM7.5 7.5h.5'/>",
	"contract": "<path d='M3 21.5h18M15.5 2.8l4.5 4.5L9 18.2l-5.5 1 1-5.5zM12.8 5.5l4.5 4.5'/>",
	"candidate": "<circle cx='10' cy='7.5' r='4.5'/><path d='M2 21c0-5 3.5-8 8-8 1 0 2 .2 3 .5M18.5 14v7.5M14.75 17.75h7.5'/>",
	"threat": "<path d='M12 3l10 18H2zM12 10v5M12 18v.3'/>",
	"target": "<circle cx='12' cy='12' r='7'/><path d='M12 2v6M12 16v6M2 12h6M16 12h6'/>",
	"final": "<path d='M4 3.5h16M12 8v12.5M5.5 14l6.5 6.5 6.5-6.5'/>",
	# ---- 卡面上的一小项 ----
	"heart": "<path d='M12 20.5C5.5 15.5 3 12 3 8.5a4.7 4.7 0 0 1 9-2 4.7 4.7 0 0 1 9 2c0 3.5-2.5 7-9 12z'" + F + "/>",
	"blade": "<path d='M20.5 3.5H16L8 11.5l4.5 4.5 8-8zM5 10.5l8.5 8.5M8.5 15.5l-5 5'/>",
	"shield": "<path d='M12 2.5l8 3v6c0 5-3.5 8-8 10-4.5-2-8-5-8-10v-6z'/>",
	"time": "<path d='M5.5 3h13M5.5 21h13M7.5 3c0 5 4.5 6 4.5 9s-4.5 4-4.5 9M16.5 3c0 5-4.5 6-4.5 9s4.5 4 4.5 9'/>",
	"probe": "<circle cx='10' cy='10' r='7'/><path d='M15.2 15.2L21.5 21.5'/>",
	"work": "<circle cx='12' cy='12' r='6'/><path d='M12 2v4M12 18v4M2 12h4M18 12h4M5 5l2.8 2.8M16.2 16.2L19 19M19 5l-2.8 2.8M7.8 16.2L5 19'/>",
	"seat": "<path d='M6 2.5V21M6 13h12v8M6 17h12'/>",
	"unfold": "<path d='M3 8h11v13H3zM8 8V3h13v13h-7'/>",
	"people": "<circle cx='9' cy='8' r='4'/><path d='M1.5 20.5c0-4.5 3-7 7.5-7s7.5 2.5 7.5 7M16 4.3a4 4 0 0 1 0 7.4M18.5 13.8c2.5.8 4 3 4 6.7'/>",
	"ally": "<circle cx='10' cy='7.5' r='4.5'/><path d='M2 21c0-5 3.5-8 8-8M12.5 17.5l3.5 3.5 6-7'/>",
	"off": "<circle cx='12' cy='12' r='9'/><path d='M5.8 5.8l12.4 12.4'/>",
	"no_cover": "<circle cx='10' cy='7.5' r='4.5'/><path d='M2 21c0-5 3.5-8 8-8M15 15l6.5 6.5M21.5 15L15 21.5'/>",
	"arrow": "<path d='M2.5 12H21M14 5l7 7-7 7'/>",
	"take": "<path d='M12 15V3M6.5 8.5L12 3l5.5 5.5M3 14v7h18v-7'/>",
	"wave": "<path d='M3 5l6 7-6 7M9.5 5l6 7-6 7M16 5l6 7-6 7'/>",
	"go": "<path d='M6 3l15 9-15 9z'" + F + "/>",
	"fold": "<path d='M4 16l8-8 8 8'/>",
	"open": "<path d='M4 8l8 8 8-8'/>",
	"lock": "<path d='M4 11h16v10H4z'" + F + "/><path d='M7.5 11V7.5a4.5 4.5 0 0 1 9 0V11'/>",
	"check": "<path d='M3.5 12.5l6 6L21 6'/>",
	"social": "<path d='M2.5 4h19v12.5H12L7 21.5v-5H2.5z'/>",
	"unseen": "<path d='M2 12c3-5 6-7.5 10-7.5S19 7 22 12c-3 5-6 7.5-10 7.5S5 17 2 12zM3.5 21.5l17-19'/>",
	"xp": "<path d='M12 2.5l2.9 6.1 6.7.9-4.9 4.6 1.2 6.7-5.9-3.2-5.9 3.2 1.2-6.7-4.9-4.6 6.7-.9z'/>",
	"bolt": "<path d='M13 2.5L4 14h7l-1 7.5L20 10h-8z'/>",
	"down": "<path d='M12 3v18M5 14l7 7 7-7'/>",
	"up": "<path d='M12 21V3M5 10l7-7 7 7'/>",
	"push": "<path d='M4 3v18M9 12h12.5M15 5.5l6.5 6.5-6.5 6.5'/>",
	# ---- 每种卡自己的图标：不和别的卡共用（tests/test_look.gd 会查） ----
	"crypto": "<path d='M7.5 4.5v15M5 4.5h9a3.7 3.7 0 0 1 0 7.5H7.5M7.5 12h7.5a3.7 3.7 0 0 1 0 7.5H5M10 2v2.5M13.5 2v2.5M10 19.5V22M13.5 19.5V22'/>",
	"hot_cash": "<rect x='2' y='11.5' width='20' height='10'/><circle cx='12' cy='16.5' r='1.5'/><path d='M8.5 7.8a5 5 0 0 1 7 0M5.5 4.5a9.5 9.5 0 0 1 13 0'/>",
	"payload": "<path d='M12 2c3.5 3 4.5 6 4.5 9.5V18h-9v-6.5C7.5 8 8.5 5 12 2zM7.5 12.5L3.5 17v4l4-3M16.5 12.5l4 4.5v4l-4-3M12 18v4'/><circle cx='12' cy='10' r='1.5'/>",
	"orbit": "<circle cx='12' cy='12' r='4.5' fill='#fff'/><ellipse cx='12' cy='12' rx='10.5' ry='4' transform='rotate(-30 12 12)'/>",
	"amr": "<path d='M1.5 11.5H11v3.5H7l-1.5 4h-3L4 15H1.5zM11 13h12M21 11v4M5 7.5h7M7 7.5v4M14.5 13l-2.5 8M14.5 13l3 8'/>",
	"exosuit": "<circle cx='12' cy='4.5' r='2.5'/><path d='M8 9.5h8v6H8zM8 10.5L3.5 13v5.5M16 10.5l4.5 2.5v5.5M9.5 15.5L8 21.5M14.5 15.5l1.5 6M5.5 21.5H9M15 21.5h3.5'/>",
	"auth": "<path d='M2 7V3h20v4M6.5 3v18h11V3M13.5 3v18M9 17h1.5'/>",
	"tie_law": "<path d='M12 3v18M7 21h10M4.5 6h15M4.5 6L2 13.5h5zM19.5 6L17 13.5h5zM2 13.5a2.5 2.5 0 0 0 5 0M17 13.5a2.5 2.5 0 0 0 5 0'/>",
	"bequest": "<path d='M2.5 5h19v14.5h-19zM2.5 5l9.5 7.5L21.5 5'/><circle cx='12' cy='13' r='2.5' fill='#fff'/>",
	"tie_press": "<path d='M3 9v5.5h4l9 5V4l-9 5zM19 8.5a4.5 4.5 0 0 1 0 6.5M7 14.5l1.5 6.5h3l-1.3-4.5'/>",
	"tie_academy": "<path d='M1.5 9L12 4l10.5 5L12 14zM6 11.5V17c3 3 9 3 12 0v-5.5M21.8 9.5V17'/>",
	"tie_army": "<path d='M2 14.5h20v1.5a4.5 4.5 0 0 1-4.5 4.5h-11A4.5 4.5 0 0 1 2 16zM5.5 14.5V9H15v5.5M15 11h8M8 9V6h4.5v3'/>",
	"tie_gang": "<circle cx='5' cy='7.5' r='2.5'/><circle cx='9.7' cy='6' r='2.5'/><circle cx='14.3' cy='6' r='2.5'/><circle cx='19' cy='7.5' r='2.5'/><path d='M2.5 12.5h19c0 4.5-3.5 7.5-9.5 7.5s-9.5-3-9.5-7.5z'/>",
	"item": "<rect x='2' y='5' width='20' height='14'/><path d='M2 10h20M6 15h4'/>",
	"evidence": "<path d='M5 18.5c1.5-2 1.8-4 1.8-6.5a5.2 5.2 0 0 1 10.4 0c0 3.5-.3 6-1.4 9M2.5 13.5C2.8 6.5 6 3 12 3s9.2 3.5 9.5 10.5M12 11.5c0 4.5-.8 7.5-2.8 10'/>",
	"crime": "<path d='M6 17v-5a6 6 0 0 1 12 0v5M3 17h18v4.5H3zM12 1.8v1.7M3.5 5l1.5 1.5M20.5 5L19 6.5'/>",
	"trouble": "<path d='M12 2c.8 4.5 6.5 6.5 6.5 12.5a6.5 6.5 0 0 1-13 0C5.5 11.5 7 10 8.3 8.5c.2 2.3 1 3.5 2.2 4C9.8 8.5 10.3 5 12 2z'/>",
	"problem": "<circle cx='10' cy='14.5' r='7' fill='#fff'/><path d='M15 9.5l2.5-2.5C18.5 5 20 6 21.5 3.5'/>",
	"mark": "<path d='M4 11.5h16V21.5H4zM7.5 11.5V7a4.5 4.5 0 0 1 8.8-1.5M12 15v3'/>",
	"site": "<path d='M6 22V3l14 5-14 5.5M2.5 22h10'/>",
	"window": "<circle cx='12' cy='13.5' r='8'/><path d='M12 13.5V9M9.5 2h5M12 2v3.5M18.8 5l1.7 1.7'/>",
	"ground_station": "<path d='M4 4a11.5 11.5 0 0 0 16 16zM12 12l5.5-5.5M9.5 19L7 22h9'/><circle cx='18.5' cy='5.5' r='1.5' fill='#fff'/>",
	"plant": "<path d='M2.5 21V10.5l6 4v-4l6 4V3h6v18zM7 18h.5M12 18h.5M17 18h.5'/>",
	"warehouse": "<path d='M2.5 2.5v19M21.5 2.5v19M2.5 10.5h19M2.5 19h19M6 6h5v4.5H6zM13 13.5h5.5V19H13zM6 15h4v4H6z'/>",
	"patron": "<path d='M2.5 8h19M6.5 8L8 2.5h8L17.5 8M7.5 8v1.5a4.5 4.5 0 0 0 9 0V8M3 21.5c0-4 3.5-6 9-6s9 2 9 6M12 15.5v6'/>",
	"captive": "<path d='M2.5 3h19v18.5h-19zM7.2 3v18.5M12 3v18.5M16.8 3v18.5'/>",
	"hostile": "<path d='M4.5 10.5a7.5 7.5 0 0 1 15 0V15c0 4-3.5 6.5-7.5 6.5S4.5 19 4.5 15zM7.5 9.5h9V13h-9z'/><path d='M10 17.5h4'/>",
	"favor": "<circle cx='8.2' cy='12' r='6'/><circle cx='15.8' cy='12' r='6'/>",
	"mission": "<path d='M5 21.5V2.5'/><path d='M5 4h14l-3.5 4.5L19 13H5z' fill='#fff'/>",
	"quarry": "<path d='M4 4h5M4 4v5M20 4h-5M20 4v5M4 20h5M4 20v-5M20 20h-5M20 20v-5'/><circle cx='12' cy='12' r='3'/>",
	"commission": "<path d='M5.5 2.8h4l2 5.2-2.7 2.2a14 14 0 0 0 5 5L16 12.5l5.2 2v4c0 1.7-1.3 2.8-3 2.7C9.5 20.7 3.3 14.5 2.8 5.8c-.1-1.7 1-3 2.7-3z'/>",
	"choice": "<path d='M12 21.5V13L4.5 5.5M12 13l7.5-7.5M4.5 11V5.5H10M14 5.5h5.5V11'/>",
	"person.1": "<path d='M7.2 8C6 1 18 1 16.8 8l-2.8-2.5-4 1z' fill='#fff'/><path d='M7.5 8.5c0 6 9 6 9 0M3 21.5c0-4 3.5-6 9-6s9 2 9 6'/>",
	"person.2": "<path d='M8 7.5a4 4 0 0 1 8 0v1.5a4 4 0 0 1-8 0zM8 7.5c-3 1-1.5 6-4 7M16 7.5c3 1 1.5 6 4 7M4 21.5c0-3.5 3-5.5 8-5.5s8 2 8 5.5M8 7.5C7 2 17 2 16 7.5'/>",
	"person.3": "<circle cx='12' cy='7.5' r='5'/><circle cx='9.8' cy='8' r='1.4'/><circle cx='14.2' cy='8' r='1.4'/><path d='M3 21.5c0-4 3.5-6 9-6s9 2 9 6M12 15.5l-2 2.5 2 3.5 2-3.5z'/>",
	"person.4": "<path d='M3 21.5c0-4 1.5-6.5 3-8V8.5a6 6 0 0 1 12 0v5c1.5 1.5 3 4 3 8'/><circle cx='12' cy='9.5' r='2.5'/>",
	"person.5": "<circle cx='12' cy='6.5' r='4'/><path d='M3 21.5V16.5l4.5-2.5h9l4.5 2.5v5M10 14l2 3.5 2-3.5'/>",
	"m:tail": "<ellipse cx='7' cy='6.5' rx='3' ry='4.5'/><ellipse cx='17' cy='10.5' rx='3' ry='4.5'/><path d='M4.8 14h4.4v1.5a2.2 2.2 0 0 1-4.4 0zM14.8 18h4.4v1.5a2.2 2.2 0 0 1-4.4 0z'/>",
	"m:audit": "<path d='M4.5 2.5h15v19h-15zM8 6h8v3.5H8zM8.3 13.5h.4M11.8 13.5h.4M15.3 13.5h.4M8.3 17.5h.4M11.8 17.5h.4M15.3 17.5h.4'/>",
	"m:approach": "<path d='M2.5 3.5h19L12 13.5zM12 13.5v8M7.5 21.5h9M6 7h12'/>",
	"m:cqc": "<path d='M4 9.5a2 2 0 0 1 4 0V7a2 2 0 0 1 4 0V6.5a2 2 0 0 1 4 0V8a2 2 0 0 1 4 0v6c0 4.5-3 7.5-8 7.5s-8-3-8-7zM8 9.5V12M12 7v5M16 8v4M4 14.5h7.5'/>",
	"m:firearms": "<path d='M6 2.5h8.5L18 20l-8.5 1.5zM7.2 8.5h8.4M8.3 14.5h8.4'/>",
	"m:infiltrate": "<path d='M7 2v20M17 2v20M7 6.5h10M7 12h10M7 17.5h10'/>",
	"m:intrusion": "<path d='M3 5h18v16.5H3zM3 10h18M8 2.5V7M16 2.5V7M9.5 13.2l5 5M14.5 13.2l-5 5'/>",
	"m:abduct": "<path d='M1.5 6h12.5v12H9M4 18H1.5V6M14 10h4.5l4 4.5V18H20M15 18h-1'/><circle cx='6.5' cy='18.5' r='2.3'/><circle cx='17.5' cy='18.5' r='2.3'/>",
	"m:wetwork": "<path d='M5.5 15.5a8.2 8.2 0 1 1 13 0v2.8H15v3.2H9v-3.2H5.5z'/><circle cx='8.8' cy='11' r='1.6' fill='#fff'/><circle cx='15.2' cy='11' r='1.6' fill='#fff'/>",
	"scheme": "<circle cx='12' cy='6' r='3.5'/><path d='M8.500 10.500h7M10 10.500c0 3.500-2 5.500-3.500 7.500h11c-1.500-2-3.500-4-3.500-7.500M5 21.500h14v-3.500H5z'/>",      # 权谋：一枚棋子
	"pawn": "<path d='M2.5 7.5H20M15.5 3L20 7.5 15.5 12M21.5 16.5H4M8.5 12L4 16.5 8.5 21'/>",
	"item.private": "<path d='M3 7V19.5h18V8.5H5A2 2 0 0 1 5 4h13v4.5M21 12h-5a2 2 0 0 0 0 4h5'/>",
	"org.pharma": "<circle cx='12' cy='12' r='3'/><circle cx='4.5' cy='5.5' r='2.3'/><circle cx='19.5' cy='5.5' r='2.3'/><circle cx='12' cy='20' r='2.3'/><path d='M6.3 7l3.4 3M17.7 7l-3.4 3M12 15v2.7'/>",
	"org.fund": "<path d='M10.5 4.5a8.7 8.7 0 1 0 9 9h-9zM14 2.5a8 8 0 0 1 7.5 7.5H14z'/>",
	"org.freight": "<circle cx='12' cy='12' r='9.5'/><path d='M2.5 12h19M12 2.5c-5.5 5.5-5.5 13.5 0 19M12 2.5c5.5 5.5 5.5 13.5 0 19'/>",
	"org.guard": "<path d='M5 3h3.5v3h2V3h3v3h2V3H19v7l-2.5 2v6h-9v-6L5 10zM4 21.5h16'/>",
	"org.trade": "<path d='M4.5 8h15l1.5 13.5H3zM8 11V6.5a4 4 0 0 1 8 0V11'/>",
	"org.clinic": "<path d='M7 3H4v5.5a4.5 4.5 0 0 0 9 0V3h-3M8.5 13v3.5a5 5 0 0 0 10 0V13'/><circle cx='18.5' cy='10.5' r='2.3'/>",
	"org.forgery": "<path d='M9 3h6v6l3 3v3H6v-3l3-3zM4 18h16v3H4z'/>",
	"place.press": "<path d='M3 9h18v8H3zM6 9V3h12v6M6 14h12v7.500H6zM9 17.500h6'/>",
	"fakeid": "<path d='M6 2.500h12v19H6zM9 18h6'/><circle cx='12' cy='10' r='3.500'/><path d='M8.500 10h7M12 6.500v7'/>",
	"printplate": "<path d='M12 2.500l9.500 9.500-9.500 9.500L2.500 12zM12 7l5 5-5 5-5-5z'/>",
	"org.smuggle": "<path d='M3 14h18l-2.500 5h-13zM8 14V8h8v6M2.500 22c2-1.500 4-1.500 6 0s4 1.500 6 0 4-1.500 7 0M19 2.500a4 4 0 1 0 2.500 6 3.500 3.500 0 0 1-2.500-6z'/>",
	"place.port": "<path d='M12 7v14M5 13c0 5 3 8 7 8s7-3 7-8M3 13h4M17 13h4M8 10.500h8'/><circle cx='12' cy='4.500' r='2.500'/>",
	"contraband": "<path d='M6 5c0-3.300 12-3.300 12 0v14c0 3.300-12 3.300-12 0zM6 5c0 3.300 12 3.300 12 0M6 12c0 3.300 12 3.300 12 0'/>",
	"chart": "<path d='M2.500 5.500l6-2.500 7 2.500 6-2.500v15.500l-6 2.500-7-2.500-6 2.500zM6 15c2-4 4 1 6-3s3-1 6-4M5 9.500h.010M18.500 14.500h.010'/>",
	"org.detect": "<circle cx='10' cy='10' r='7'/><path d='M15.500 15.500l6 6M10 6.500a3.500 3.500 0 0 0-3.500 3.500'/>",
	"place.den": "<path d='M3 21.500V5.500l9-3 9 3v16M9 21.500v-9h6v9M12 8.500v-4M9.500 8.500h5l1.500 2.500h-8z'/>",
	"casefile": "<path d='M5 4h14v17.500H5zM9 2.500h6v3.500H9zM8 11h8M8 14.500h8M8 18h5'/>",
	"bug": "<circle cx='12' cy='13' r='4.500'/><path d='M12 8.500V4M9 4h6M5 7.500a9.500 9.500 0 0 0 0 11M19 7.500a9.500 9.500 0 0 1 0 11M12 13h.010'/>",
	"org.merc": "<path d='M4 3l16 18M20 3L4 21M4 3h3.500M4 3v3.500M20 3h-3.500M20 3v3.500'/><circle cx='12' cy='12' r='3'/>",
	"place.barracks": "<path d='M2.500 21.500V11l9.500-6 9.500 6v10.500M2.500 21.500h19M7 21.500v-6h10v6M12 5V2M12 2h4v2h-4'/>",
	"dogtag": "<path d='M8.500 6.500h7a2 2 0 0 1 2 2V19a2.500 2.500 0 0 1-2.500 2.500H9A2.500 2.500 0 0 1 6.500 19V8.500a2 2 0 0 1 2-2zM9.500 13h5M9.500 16.500h5M8 6.500C8 3 16 3 16 6.500'/><circle cx='12' cy='9.500' r='.800'/>",
	"decoy": "<path d='M13 5v9.500a4.500 4.500 0 0 1-9 0V12l2.500 2.500M16.500 10h5v7h-5zM18 13h2'/><circle cx='13' cy='3.500' r='1.500'/>",
	"deed": "<path d='M3 11.500l9-7.500 9 7.500M6 9.500V20h12V9.500'/><circle cx='12' cy='14' r='2.500'/><path d='M10.500 16v3.500l1.500-1 1.500 1V16'/>",
	"idkit": "<path d='M3 5.500h18v13H3z'/><circle cx='8.500' cy='10.500' r='2'/><path d='M5.500 16a3 3 0 0 1 6 0M14 9.500h4.500M14 12.500h4.500M14 15.500h2.500'/>",
	"safe": "<path d='M3.500 3.500h17v15h-17zM6 18.500V21M18 18.500V21M17.500 8v6'/><circle cx='10.500' cy='11' r='3.500'/><path d='M10.500 7.500V5.500M10.500 14.500v2M7 11H5M14 11h2'/>",
	"dead": "<path d='M6 21V9a6 6 0 0 1 12 0v12zM3 21h18M12 8v6.500M9.500 10.500h5'/>",
	"armor": "<path d='M8 2.500L4 5v6l2.500 1v9h11v-9L20 11V5l-4-2.500a4 4 0 0 1-8 0zM6.500 15.500h11M10 15.500v5.500M14 15.500v5.500'/>",
	"plasma": "<path d='M12 2.500C8 8 5.500 11.500 5.500 15a6.500 6.500 0 0 0 13 0c0-3.500-2.500-7-6.500-12.500zM9 15a3 3 0 0 0 3 3'/>",
	"organ": "<path d='M12 21C6 16.500 3 13 3 9a4.500 4.500 0 0 1 9-1.500A4.500 4.500 0 0 1 21 9c0 4-3 7.500-9 12zM12 7.500V3M9.500 3h5M7 11h3l1.500-2.500 2 5L15 11h2'/>",
	"org.crypto": "<path d='M12 2.5l8.2 4.75v9.5L12 21.5l-8.200-4.750v-9.500zM9.500 8h3.500a2 2 0 0 1 0 4H9.500zM9.500 12h4a2 2 0 0 1 0 4h-4zM9.500 8v8'/>",
	"place.power": "<path d='M4 3h16v18H4zM13 6.500l-4 6h3l-1 5 4-6.500h-3z'/>",
	"place.racks": "<path d='M3 3h7.500v18H3zM13.500 3H21v18h-7.500zM5.500 7h2.500M5.500 11h2.500M5.500 15h2.500M16 7h2.500M16 11h2.500M16 15h2.500'/>",
	"place.rig": "<path d='M3 4h18v5H3zM3 10.500h18v5H3zM6 6.500h1M6 13h1M10 6.500h8M10 13h8M12 15.500v3M6.500 21.500h11M6.500 18.500h11v3h-11z'/>",
	"wallet": "<path d='M9 2.500h6v19H9zM11 5.500h2M11 16h2v2.500h-2zM12 2.500v-1'/>",
	"miner": "<path d='M2.500 7h19v10h-19z'/><circle cx='8' cy='12' r='3'/><circle cx='16' cy='12' r='3'/><path d='M8 12h.010M16 12h.010'/>",
	"coin": "<circle cx='12' cy='12' r='9.500'/><path d='M9.500 7.500h3.500a2.200 2.200 0 0 1 0 4.500H9.500zM9.500 12h4a2.200 2.200 0 0 1 0 4.500h-4zM9.500 7.500v9M11 5.500v2M13.500 5.500v2M11 16.500v2M13.500 16.500v2'/>",
	"org.cartel": "<path d='M12 21.500V11M12 11c0-4 0-6.500 0-8.500M12 11c-3-1-5.500-3-7-6M12 11c3-1 5.500-3 7-6M12 14c-3.500 0-6.500-1-9-3M12 14c3.500 0 6.500-1 9-3M12 17c-2 1-4 1.500-6 1.500M12 17c2 1 4 1.500 6 1.500'/>",
	"place.dry": "<path d='M2.500 5.500h19M5 5.500v6h4v-6M10.500 5.500v8h3.500v-8M15.500 5.500v5H19v-5M4 21.500V3M20 21.500V3M2 21.500h20'/>",
	"place.pack": "<path d='M3 8h18v13H3zM3 8l3-5h12l3 5M12 3v5M9 13h6v4H9z'/>",
	"place.cook": "<path d='M4 9.500h16v6.500a4 4 0 0 1-4 4H8a4 4 0 0 1-4-4zM1.500 11.500H4M20 11.500h2.500M9 6.500c0-1.500 1.500-1.500 1.500-3.500M13.500 6.500c0-1.500 1.500-1.500 1.500-3.500M7 22.500h10'/>",
	"brick": "<path d='M2.500 9h13v9h-13zM2.500 9l5.500-4h13.500l-6 4M21.500 5v9l-6 4M9 9v3.500M9 14.500V18M2.500 13.500h13'/>",
	"ledger.dark": "<path d='M2.500 5c3-1.500 6.500-1.500 9.500 0 3-1.500 6.500-1.500 9.500 0v14c-3-1.500-6.500-1.500-9.500 0-3-1.500-6.500-1.500-9.500 0zM12 5v14M5.500 9.500l3.500 4M9 9.500l-3.500 4'/>",
	"powder": "<path d='M5 4h14l-1.500 16.500h-11zM5 4l2-2h10l2 2M8.500 9h7M9 13l6 4M15 13l-6 4'/>",
	"org.arms": "<path d='M2.500 9h13v4h-13zM15.500 10h6v2h-6zM5 13l-1.500 6.500h4L9 13M10.500 13v3h3.500v-3M6 9V7h4v2'/>",
	"place.boxes": "<path d='M2.500 13h9v8h-9zM12.500 13h9v8h-9zM7 4h10v8H7zM5 13v8M8.500 13v8M15 13v8M18.500 13v8M10 4v8M14 4v8'/>",
	"place.mod": "<path d='M3 21.500h18M5 21.500v-6h14v6M14.500 3.500a4 4 0 0 0-4.500 5.500l-5 5 2 2 5-5a4 4 0 0 0 5.500-4.500l-2.500 2.500-2-2z'/>",
	"place.armory": "<path d='M3 3h18v18H3zM7 6.500v11M11 6.500v11M15 6.500v11M19 6.500v0M5.500 17.500h11M6 6.500h2M10 6.500h2M14 6.500h2'/>",
	"guncase": "<path d='M2.500 7.500h19v12h-19zM8.500 7.500v-3h7v3M2.500 12.500h19M10.500 11.500h3v2.500h-3z'/>",
	"orderslip": "<path d='M6 2.500h12v19l-3-2-3 2-3-2-3 2zM9 7h6M9 11h6M9 15h3'/>",
	"silencer": "<path d='M2.500 8.500h8v4h-8zM10.500 9h11v3h-11zM13.500 9v3M16.500 9v3M19.500 9v3M4 12.500l-1 6h3.500l1.500-6'/>",
	"org.hawala": "<path d='M3.500 8.500h13l-3.500-4M20.500 15.500h-13l3.500 4'/><circle cx='12' cy='12' r='10'/>",
	"place.counter": "<path d='M2.500 12h19v9.500h-19zM5 12V5h14v7M9 5v7M15 5v7M10 16.500h4'/>",
	"place.books": "<path d='M3 21.500h18M5 21.500V4h3.500v17.500M9.500 21.500V7H13v14.500M14 21.500l-1-13 3.500-.5 2 13.500M6 8h1.500M10.500 11h1.500'/>",
	"place.exchange": "<path d='M3 10l9-7 9 7M5 10v11.500h14V10M8.500 14h7l-2.500-2.500M15.500 17.500h-7l2.500 2.500'/>",
	"draft": "<path d='M2.500 6h19v12h-19zM5.500 9.500h6M5.500 13h4M14 14.500c1.500-2 2.500 1.500 4-.5s1.500-1 2-.5'/>",
	"codebook": "<path d='M5 2.500h14v19H5zM5 6.500h14M8.500 10.500h.010M12 10.500h.010M15.500 10.500h.010M8.500 14h.010M12 14h.010M15.500 14h.010M8.500 17.500h.010M12 17.500h.010M15.500 17.500h.010'/>",
	"org.bank": "<path d='M5 2.5h14v19H5zM5 8.8h14M5 15.2h14M10.5 5.7h3M10.5 12h3M10.5 18.4h3'/>",
	"place.office": "<path d='M4 21.5h10M9 21.5L5 13l7-6M10.5 8.5L15 3l6.5 6z'/>",
	"place.dock": "<path d='M2.5 14.5h19L19 20.5H5zM5 14.5V10h4.7v4.5M9.7 14.5V5.5h4.6v9M14.3 10H19v4.5'/>",
	"place.watch": "<path d='M3.5 6.5L18 3l2.5 7L6 14zM20.5 10l1.5 3M10 13v4.5H3M3 14v7'/>",
	"place.pharmacy": "<path d='M3 10.5h18c0 5-3 8-6 9.5H9c-3-1.5-6-4.5-6-9.5zM11.5 10.5L17.5 2.5M7 21.5h10'/>",
	"place.branch": "<ellipse cx='12' cy='6' rx='8.5' ry='3.5'/><path d='M3.5 6v12c0 4.7 17 4.7 17 0V6M3.5 12c0 4.7 17 4.7 17 0'/>",
	# ---- 特殊的卡：氛围、名声、方法、专线、收购单（见 SPECIAL） ----
	"mood.calm": "<path d='M2 17.500h20M6 17.500a6 6 0 0 1 12 0M12 3.500V8M3.500 9l3 2.500M20.500 9l-3 2.500M6 21.500h12'/>",
	"mood.charm": "<circle cx='12' cy='9' r='3'/><path d='M6.500 21.500v-1.500a5.500 5.500 0 0 1 11 0v1.500M7 4a7 7 0 0 0 0 10M17 4a7 7 0 0 1 0 10M3.500 2a11.500 11.500 0 0 0 0 14M20.500 2a11.500 11.500 0 0 1 0 14'/>",
	"fame.cold": "<path d='M12 1.500v21M2.900 6.750l18.200 10.500M21.100 6.750L2.900 17.250M8.500 3l3.500 3.500L15.500 3M8.500 21l3.500-3.500 3.500 3.500M2.500 11l4.700-1.300L5.900 5M21.500 13l-4.700 1.300 1.300 4.700M21.500 11l-4.700-1.300L18.100 5M2.500 13l4.700 1.300L5.900 19'/>",
	"fame.charm": "<path d='M2.500 6.500l5 5L12 3.500l4.500 8 5-5-2.500 11H5zM5 21.500h14'/>",
	"way.purge": "<path d='M3.500 6.500h17M9 6.500V3h6v3.500M5.500 6.500l1 15h11l1-15M10 10.500v7M14 10.500v7'/>",
	"way.lure": "<path d='M1.500 19.500h21M3 19.500a9 9 0 0 1 18 0M6 11.500l2.500 5 3.500-6 3.500 6 2.500-5M12 10.500v-7M9 3.500h6'/>",
	"way.feynman": "<path d='M2.500 3h19v12.500h-19zM8.500 15.500l-2 6M15.500 15.500l2 6M6.500 7h6M6.500 11h10'/>",
	"way.trade": "<path d='M2.500 18.500l5-6 4 3.500 5-8 5 5M17 4.500h4.500V9M2.500 21.500h19'/><circle cx='6' cy='6' r='3.500'/>",
	"way.scout": "<path d='M3 20.500c2-5 4-2 6-6s3-7 6.500-7M13 14.500a4 4 0 1 0 8 0 4 4 0 1 0-8 0M19.800 17.300l2.700 2.700M3 5.500h3M4.500 4v3M9 2.500h2'/>",
	"cuffs": "<circle cx='6.500' cy='15.500' r='5'/><circle cx='17.500' cy='15.500' r='5'/><path d='M6.500 10.500V5.500h11v5'/>",
	"door": "<path d='M2 21.500h20M5.500 21.500V2.500h13v19M8.500 5.500h7v4h-7M15 14.500h.010'/>",
	"abacus": "<path d='M2.500 3h19v18h-19zM8 3v18M16 3v18'/><path d='M5.500 8.500h5M5.500 13h5M13.500 11h5M13.500 16.500h5' stroke-width='3.500'/>",
	"pushpin": "<path d='M7 2.500h10M9 2.500v7L5.500 14.500h13L15 9.500v-7M12 14.500v7.500'/>",
	"basket": "<path d='M2 9.500h20l-2.500 12h-15zM7 9.500L10.500 2.500M17 9.500L13.500 2.500M9 13.500v4M15 13.500v4'/>",
	# ---- 特工和人才：按出身画（bg.出身） ----
	"bg.ghost": "<g stroke-dasharray='2.6 3.4'><circle cx='12' cy='7.5' r='5'/><path d='M2.5 21.5c0-4.5 4-7 9.5-7s9.5 2.5 9.5 7'/></g>",
	"bg.clergy": "<path d='M10 2h4v5.5h5v4h-5V22h-4V11.5H5v-4h5z'/>",
	"bg.outlaw": "<path d='M11 2.5V15H3zM14 6v9h6zM2 18h20l-2.5 3.5h-15z'/>",
	"bg.exintel": "<circle cx='6.5' cy='16.5' r='4.5'/><circle cx='17.5' cy='16.5' r='4.5'/><path d='M11 15.5h2M3 13.5L6 4h3.5v9M21 13.5L18 4h-3.5v9'/>",
	"bg.banker": "<path d='M6.5 4h11L22 10 12 21.5 2 10zM2 10h20M8.5 10L12 21.5 15.5 10'/>",
	"bg.hacker": "<ellipse cx='12' cy='14.5' rx='4.5' ry='6.5'/><path d='M12 11v10M7.5 12.5L3 10.5M16.5 12.5l4.5-2M7.5 17L3 20M16.5 17l4.5 3M9.5 8.5L7 3.5M14.5 8.5L17 3.5'/>",
	"bg.medic": "<path d='M12 2v20M7 5.5c0 4.5 10 3 10 7.5s-8 2.5-8 6.5'/><circle cx='12' cy='3' r='1.3' fill='#fff'/>",
	"bg.soldier": "<path d='M7 2l5 8.5L17 2M10.5 2L12 5M13.5 2'/><circle cx='12' cy='16' r='5.5'/><circle cx='12' cy='16' r='1.5' fill='#fff'/>",
	"bg.journalist": "<path d='M2 7.5h5.5l2-3.5h5l2 3.5H22V20H2z'/><circle cx='12' cy='13.5' r='3.5'/>",
	"bg.diplomat": "<path d='M6.5 17.5V3.5h11v14M6.5 13h11M2 17.5c3 3 17 3 20 0'/>",
	"bg.fixer": "<g transform='matrix(-1 0 0 1 24 0)'><path d='M10 14a4.5 4.5 0 0 0 6.4 0l3.6-3.6A4.5 4.5 0 0 0 13.6 4L12 5.6M14 10a4.5 4.5 0 0 0-6.4 0L4 13.6A4.5 4.5 0 0 0 10.4 20l1.6-1.6'/></g>",
	"bg.somnologist": "<path d='M12.5 3H21l-8.5 9.5H21M3 13h6.5L3 21h6.5'/>",
}

## 借用别的图标：左边是用到它的名字，右边是画好的那一个。
const SAME := {
	"special.mission": "check", "special.quarry": "check", "tier": "bolt", "special.launder": "cash", "special.steal": "target", "hurt": "infirmary", "armor": "plate", "stun": "flashbang", "wary": "unseen", "special.resolve": "check", "special.heat": "threat", "special.law": "evidence",
	"skill.probe": "probe", "skill.ops": "target", "skill.force": "blade", "skill.tech": "data", "skill.sci": "sample",
	"skill.finance": "desk", "skill.social": "social", "skill.*": "agent",
	"special.cool": "unseen", "special.talent": "agent", "special.xp": "xp", "special.lesson": "manual", "special.learn": "manual", "special.build": "check",
	"alarm": "wave",
	"stage.recon": "probe", "stage.sabotage": "off", "stage.kidnap": "lock", "stage.kill": "blade", "stage.trace": "probe",
	"special.identify": "probe", "special.abduct": "lock", "special.kill": "blade", "special.erase": "check", "special.cut": "down",
	"special.dig": "take",
	"talent": "candidate", 
	"tag.muscle": "tie_gang", "tag.fixer": "tie_law", "special.approach": "social", "special.aid": "blade",
	"special.fix": "check", "hypo.money": "cash", "hypo.people": "people", "hypo.leverage": "dossier",
	"test.oath": "blade", "test.task": "work", "test.pledge": "people",
	"special.scout": "down", 
	"tag.heavy": "tie_army",
	"lesson": "manual", "tag.lesson": "manual", "foe": "threat", "band.crush": "check", "band.edge": "shield", "band.loss": "off",
	"special.hire": "candidate", "special.dismiss": "seal", "special.cover": "down",
	"special.lead": "account", "special.bequest": "seal",
	"special.perk_store": "crate", "special.perk_crew": "people", "special.perk_market": "offer", "special.perk_payout": "cash",
}

## 特殊的卡各画各的：同一类里每一张都认得出是哪一张。左边是 special() 拼出来的名字
const SPECIAL := {
	"mood.cold": "trouble", "mood.calm": "mood.calm", "mood.charm": "mood.charm",
	"fame.cold": "fame.cold", "fame.calm": "payload", "fame.charm": "fame.charm",
	"way.abduct": "m:abduct", "way.kill": "m:wetwork", "way.snipe": "target", "way.purge": "way.purge", "way.lure": "way.lure",
	"way.offload": "take", "way.feynman": "way.feynman", "way.scout": "way.scout", "way.trade": "way.trade",
	"foe.打手": "m:cqc", "foe.绑匪": "cuffs", "foe.说客": "m:approach", "foe.查账人": "abacus", "foe.黑客": "firmware", "foe.爆破手": "problem", "foe.狙击手": "scope",
	"double": "disguise", "line": "wild", "marked": "hot_cash", "house": "door", "order": "basket", "project": "plan", "cause": "mission",
	"buzz.crypto": "buzz.crypto", "buzz.fight": "buzz.fight", "buzz.wreck": "buzz.wreck", "buzz.hoard": "buzz.hoard", "buzz.safe": "buzz.safe",
	"buzz.scandal": "buzz.scandal", "buzz.bounty": "buzz.bounty", "buzz.insider": "buzz.insider", "buzz.debris": "buzz.debris", "buzz.relief": "buzz.relief",
	"buzz.convoy": "buzz.convoy", "buzz.turf": "buzz.turf", "buzz.break": "buzz.break",
}

const PEOPLE := 6      # person、person.1 … person.5
## 生成的组织、地点、物件是哪一种（defs.gd 里的写法）→ 图标。地点和它将来变成的设施用同一个。
const OF_SUB := {
	"药企": "org.pharma", "基金": "org.fund", "货运": "org.freight", "安保": "org.guard", "贸易": "org.trade", "医疗": "org.clinic", "银行": "org.bank",
	"贩毒集团": "org.cartel", "晾晒场": "place.dry", "分装间": "place.pack", "制毒间": "place.cook", "货包": "brick", "暗账": "ledger.dark", "毒品": "powder",
	"军火商": "org.arms", "集装箱场": "place.boxes", "改装间": "place.mod", "军械铺": "place.armory", "枪箱": "guncase", "订货单": "orderslip", "消音武器": "silencer",
	"地下钱庄": "org.hawala", "柜台": "place.counter", "账房": "place.books", "兑换点": "place.exchange", "汇票": "draft", "密码本": "codebook",
	"造假团伙": "org.forgery", "纸库": "warehouse", "制版间": "lab", "印刷间": "place.press", "假证件": "fakeid", "印版": "printplate",
	"走私团伙": "org.smuggle", "泊位": "place.dock", "暗舱": "warehouse", "暗港": "place.port", "私货": "contraband", "航线图": "chart",
	"侦探社": "org.detect", "接待室": "place.office", "资料室": "place.office", "暗室": "place.den", "卷宗": "casefile", "窃听器": "bug",
	"佣兵团": "org.merc", "营房": "place.watch", "靶场": "range", "兵营": "place.barracks", "军牌": "dogtag", "雇佣合同": "contract",
	"方法": "scheme", "交易所": "org.crypto", "配电房": "place.power", "机柜间": "place.racks", "机房": "place.rig", "冷钱包": "wallet", "矿机": "miner", "虚拟货币": "coin",
	"车间": "lab", "档案室": "place.office", "修理间": "garage", "器械库": "place.watch", "库房": "warehouse", "化验室": "lab", "票据间": "place.branch", "麻醉药": "sedative",
	"实验室": "lab", "仓库": "warehouse", "办公室": "place.office", "会所": "lounge", "码头": "place.dock", "车场": "garage", "训练场": "range", "猎手小屋": "scope", "场外交易点": "desk", "安全账户": "strongroom", "加密钱包": "wallet",
	"值班室": "place.watch", "门店": "shopfront", "货栈": "depot", "病房楼": "ward", "药房": "place.pharmacy", "营业部": "place.branch", "保管库": "vault", "金库": "safe",
	"账户": "item", "私人账户": "item.private", "离岸账户": "offshore", "核心技术": "blueprint",
	"零件": "components", "化学品": "sample", "情报": "dossier",
	"原料库": "warehouse", "零件库": "warehouse", "药品库": "warehouse", "化工仓": "warehouse", "装备库": "place.watch", "装具库": "place.watch", "样票室": "warehouse", "备件库": "depot", "代工厂": "shopfront",
	"孵化器": "place.office", "信息中心": "server", "通讯室": "comms", "器材室": "workshop", "修械间": "workshop", "兵工坊": "place.mod",
	"民用车间": "shopfront", "精工车间": "workshop", "电子车间": "terminal", "军工车间": "place.mod", "装配间": "place.assembly",
	"军工企业": "org.defense", "燃料库": "place.fuel", "总装车间": "garage", "弹头": "warhead", "图纸": "blueprint",
	"电子厂": "plant", "元件库": "warehouse", "试产线": "terminal", "晶圆": "wafer", "固件": "firmware",
	"燃烧瓶": "molotov", "门禁卡": "keycard", "行情终端": "desk", "提神药": "stim", "神经增强剂": "adrenaline", "调查报告": "report", "针孔相机": "pinhole", "烟幕弹": "smoke",
	"仿真面具": "hostile", "勒索软件": "ransom", "信号干扰器": "jammer", "加密芯片": "cipher", "炸药": "bomb", "催泪瓦斯": "gas", "狙击枪": "sniper", "模块化武器": "modular", "账户破解器": "breaker", "假钞": "fakecash",
	"样本": "labkit", "配方": "recipe", "合同": "contract", "账册": "books", "货柜": "crate", "提单": "papers", "武器箱": "ammo", "名单": "intel",
	"藏品": "antique", "货样": "supplies", "病历": "briefing", "药品": "meds", "保险箱": "strongroom", "凭证": "auth",
	"礼物": "gift", "把柄": "dossier", "设备": "toolkit", "武器": "sidearm", "打手": "tie_gang", "人才": "tie_gang", "血浆": "plasma", "器官": "organ", "一次性手机": "burner", "联络站": "comms", "专线": "wild", "护甲": "armor", "反器材步枪": "amr", "外骨骼": "exosuit", "无人机": "drone", "速成手册": "primer", "金条": "bullion", "道上人脉": "tie_gang", "官面人脉": "tie_law", "媒体人脉": "tie_press", "学界人脉": "tie_academy", "军方人脉": "tie_army", "假护照": "idkit", "假产权证": "deed", "爆破手": "tie_gang", "狙击手": "tie_gang", "假账户": "decoy", "绑匪": "tie_gang", "说客": "tie_gang", "查账人": "tie_gang", "@market.sub": "offer",
}

const TEXT_GAP := 3.0      # 小项的图标和数字之间
static var _tex := {}


static func has(name: String) -> bool:
	return ART.has(real(name))


## 这个名字画哪一个图标：卡面小项里写的可以是图标名，也可以是东西的种类（OF_SUB）
static func real(name: String) -> String:
	name = OF_SUB.get(name, name)
	return SAME.get(name, name)


## 特殊的卡叫什么（SPECIAL 里的名字）；普通的卡是 ""。e 是快照里这张卡另外的样子，sub 是卡上的小字
static func special(e: Dictionary, sub := "") -> String:
	if e.has("mood"):
		return ("mood." if e.has("left") else "fame.") + str(e.mood)
	if e.has("buzz"):
		return "buzz." + str(e.buzz)
	if e.has("method"):
		return "way." + str(e.method)
	if e.has("sent") and SPECIAL.has("foe." + sub):
		return "foe." + sub
	for k in ["double", "line", "marked", "cause"]:
		if e.has(k):
			return k
	return str(e.does) if e.get("does", "") in ["house", "order", "project"] else ""


## 卡面上的主图标。教材（m:方法名）画它教的那件事；还没画的画成书。
## 特工和人才看出身，招进来前后是同一个图标；没有出身的特工画帽子。组织、地点、物件看它是哪一种（sub）。人是生成的，画几种不同的长相，按名字挑：同一个人到哪块板上都一样，长相没有含义。
static func of_card(type: String, name := "", sub := "") -> String:
	if type.begins_with("m:"):
		return type if ART.has(type) else "manual"
	if type == "person" and name != "":
		var k := posmod(name.hash(), PEOPLE)
		return type if k == 0 else "person.%d" % k
	if type == "agent" or type == "talent":      # sub 是出身的名字：@bg.出身.name
		var pic := sub.trim_prefix("@").trim_suffix(".name")
		return pic if ART.has(pic) else type
	if type == "job":
		return "commission"
	if type == "goods":
		return OF_SUB.get(sub, "supplies")
	return OF_SUB.get(sub, type) if type in ["org", "place", "item"] else type


static func _texture(name: String, px: int) -> Texture2D:
	var key := "%s:%d" % [name, px]
	if not _tex.has(key):
		if _tex.size() > 1500:      # 缩放镜头会不断要新的大小
			_tex.clear()
		_tex[key] = ImageTexture.create_from_image(image(name, px))
	return _tex[key]


static func image(name: String, px: int) -> Image:
	var img := Image.new()
	img.load_svg_from_string("<svg xmlns='http://www.w3.org/2000/svg' width='24' height='24' viewBox='0 0 24 24'>"
		+ "<g fill='none' stroke='#fff' stroke-width='2' stroke-linejoin='round' stroke-linecap='round'>%s</g></svg>" % ART[name], px / 24.0)
	return img


## pos 是左上角。和字一样落在整像素上。
static func draw(ci: CanvasItem, name: String, pos: Vector2, size: float, color: Color, zoom := 1.0) -> void:
	name = real(name)
	if not ART.has(name) or color.a <= 0.0:
		return
	var posed := UI.base != Transform2D.IDENTITY
	if posed:
		zoom *= UI.base.y.y
	var stretch := ci.get_viewport().get_stretch_transform()      # 窗口比设计尺寸大多少：按屏幕上真正的像素画，放大了也不糊
	zoom *= stretch.get_scale().y
	var px := maxi(1 if posed else 8, roundi(size * zoom))
	var t := stretch * ci.get_viewport_transform() * UI.base
	var at: Vector2 = t.affine_inverse() * (t * pos).round()
	ci.draw_texture_rect(_texture(name, px), Rect2(at, Vector2.ONE * px / zoom), false, color)


## 一行“图标 + 数字”怎么排。有数字的从 0、col、col×2……这几条竖线开始，单独的图标紧跟着排。
## 这样排会超出 room，就不管竖线、一个挨一个；还超出，图标和字再小一档、两档。
## 返回 [图标多大, 字号, [每一项的左边……], 整行多宽]。
static func layout(items: Array, room: float, size: float, col: float, fs: int) -> Array:
	var out: Array = []
	for t in [[size, fs, col], [size, fs, 0.0], [size - 2.0, UI.F_NOTE, 0.0], [size - 5.0, UI.F_NOTE, 0.0]]:
		var x := 0.0
		var right := 0.0
		var at: Array = []
		for it in items:
			at.append(x)
			var text := str(it[1])
			right = x + t[0] + (0.0 if text == "" else TEXT_GAP + UI.width(text, t[1], true))
			if text == "":
				x = right + 4.0
			elif t[2] > 0.0:
				x = ceilf((right + 2.0) / t[2]) * t[2]
			else:
				x = ceilf(right) + 4.0
		out = [t[0], t[1], at, right]
		if right <= room:
			break
	return out


## 画一行“图标 + 数字”，不超出 room。pos 是这一行的左上角，行高就是 size。返回每一项占的框。
static func row(ci: CanvasItem, pos: Vector2, items: Array, room: float, size: float, col: float, fs: int, color: Color, zoom := 1.0) -> Array:
	var how := layout(items, room, size, col, fs)
	var s: float = how[0]
	var out: Array = []
	for i in items.size():
		var at := pos + Vector2(how[2][i], (size - s) * 0.5)
		var text := str(items[i][1])
		if how[2][i] + s + (0.0 if text == "" else TEXT_GAP + UI.width(text, how[1], true)) > room + 0.5:      # 最小一档还放不下：不画到卡外面去，全的在说明面板里
			break
		draw(ci, items[i][0], at, s, color, zoom)
		UI.write(ci, at + Vector2(s + TEXT_GAP, s * 0.5 + how[1] * 0.36), text, how[1], true, color, zoom)
		out.append(Rect2(at, Vector2(s + (0.0 if text == "" else TEXT_GAP + UI.width(text, how[1], true)), s)).grow(2.0))
	return out
