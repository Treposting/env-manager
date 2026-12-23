.PHONY: test app run dmg clean

test:
	swift test

app:
	./scripts/build-app.sh

run: app
	open "build/Env Manager.app"

dmg:
	./scripts/make-dmg.sh

clean:
	rm -rf .build build
