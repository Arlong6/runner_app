# RunnerApp 開發指令：make generate / make test（單元測試）/ make uitest（UI 測試，較慢）

.PHONY: generate test uitest snapshot

DERIVED_DATA := $(CURDIR)/build

# 挑最新 iOS runtime 的第一台 iPhone（同 DayWord/Makefile），可用 TEST_DESTINATION 覆蓋
TEST_DESTINATION ?= $(shell xcrun simctl list devices available 2>/dev/null | awk \
	'/^-- iOS /{split($$3, v, "."); os = v[1] * 1000 + v[2]; next} /^--/{os = 0; next} \
	os > best && /^ +iPhone/ && match($$0, /\([0-9A-F-]+\)/){best = os; id = substr($$0, RSTART + 1, RLENGTH - 2)} \
	END{if (id != "") print "platform=iOS Simulator,id=" id}')
NO_SIMULATOR = 找不到可用的 iPhone 模擬器：到 Xcode → Settings → Components 安裝 iOS，或用 TEST_DESTINATION 指定

generate:
	xcodegen generate

test: generate
	@test -n "$(TEST_DESTINATION)" || { echo "$(NO_SIMULATOR)" >&2; exit 1; }
	xcodebuild test \
	  -project RunnerApp.xcodeproj \
	  -scheme RunnerApp \
	  -destination '$(TEST_DESTINATION)' \
	  -derivedDataPath $(DERIVED_DATA) \
	  -only-testing:RunnerAppTests \
	  -quiet

# UI 測試（XCUITest，會在模擬器開 App 點畫面；比 make test 慢，平常改程式跑 make test 即可）
uitest: generate
	@test -n "$(TEST_DESTINATION)" || { echo "$(NO_SIMULATOR)" >&2; exit 1; }
	xcodebuild test \
	  -project RunnerApp.xcodeproj \
	  -scheme RunnerApp \
	  -destination '$(TEST_DESTINATION)' \
	  -derivedDataPath $(DERIVED_DATA) \
	  -only-testing:RunnerAppUITests \
	  -quiet

# 把網站資料複製成內附快照（發版前跑一次）
snapshot:
	cp ../docs/races.json RunnerApp/Resources/races-snapshot.json
