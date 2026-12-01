# Versijos ir release APK (Trello #18)

## Kaip skaičiuojama versija

Kiekvienas `Build APK` workflow paleidimas (task-* push, PR į main, push į main)
gauna versiją iš eilės:

- `versionCode` = `github.run_number`
- `versionName` = `MAJOR.MINOR` iš `pubspec.yaml` + `.` + `github.run_number` (pvz. `1.0.57`)

Kadangi `run_number` bendras visiems paleidimams, kiekviena nauja versija didesnė už
ankstesnę ir Android update visada priimamas. `pubspec.yaml` laikoma tik `MAJOR.MINOR`
dalis: jei norisi `2.0.x`, pakeisk `version: 2.0.0+1` ir sumerginsi PR.

## Kas vyksta po merge į main

1. `build-apk`: `flutter analyze` ir `flutter test`.
2. `release-apk`: `flutter build apk --release`, pasirašoma keystore iš GitHub secrets.
3. `tool/ci/verify_release_apk.sh` patikrina, kad APK nepasirašytas debug raktu ir turi
   teisingą `versionCode` / `versionName`.
4. Sukuriamas GitHub Release `v<versija>` su `foodplaner-<versija>.apk`. Changelog yra
   sumerginto PR pavadinimas.

task-* šakos ir PR toliau gauna debug APK (artifact `foodplaner-debug-apk`).

## Keystore (vieną kartą)

Be **to paties** keystore nebus galima atnaujinti jau įdiegtos versijos, todėl jį
sukurk vieną kartą ir išsaugok saugiai (pvz. slaptažodžių tvarkyklėje kartu su
slaptažodžiu). Pametus keystore, programėlę teks ištrinti ir įdiegti iš naujo.

Mac'e:

```sh
keytool -genkeypair -v -keystore ~/foodplaner-upload.jks -storetype PKCS12 \
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

PKCS12 keystore naudoja vieną slaptažodį, todėl `ANDROID_KEY_PASSWORD` yra toks pat
kaip `ANDROID_KEYSTORE_PASSWORD`.

Įdėk į GitHub secrets (repo → Settings → Secrets and variables → Actions) arba per `gh`:

```sh
base64 -i ~/foodplaner-upload.jks | gh secret set ANDROID_KEYSTORE_BASE64 -R aivars17/foodplaner
gh secret set ANDROID_KEYSTORE_PASSWORD -R aivars17/foodplaner   # įvesk slaptažodį
gh secret set ANDROID_KEY_ALIAS -R aivars17/foodplaner --body upload
gh secret set ANDROID_KEY_PASSWORD -R aivars17/foodplaner        # tas pats slaptažodis
```

Jei secrets nėra, `release-apk` job'as po merge į main baigiasi klaida
„Trūksta keystore secrets“ ir release nesukuriamas.

### Release build lokaliai

Sukurk `android/key.properties` (jis `.gitignore`, į git nepatenka):

```properties
storeFile=/Users/<vartotojas>/foodplaner-upload.jks
storePassword=...
keyAlias=upload
keyPassword=...
```

Be šio failo `flutter build apk --release` pasirašo debug raktu, kaip anksčiau.

## Pirmas release įdiegimas

Debug APK ir release APK pasirašyti skirtingais raktais, todėl release versijos
negalima įdiegti ant debug versijos. Pirmą kartą debug versiją reikia ištrinti.
Kartu ištrinami ir telefone saugomi planai, nebent jie sinchronizuoti per LAN serverį.
