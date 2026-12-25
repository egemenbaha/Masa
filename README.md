# Masa

Masa, macOS menü çubuğundan yönetilen bir ekran filtresidir. **Kâğıt**, **Kehribar** veya **Loş** tonunu seçip yoğunluğu ve dokuyu ayarlayabilirsiniz. Paneldeki LaTeX denklemi ve grafik, filtreyi tüm ekrana uygulamadan önce sonucu gösterir.

**v0.2.0** · macOS 13 ve üzeri · Apple Silicon ve Intel · [Masa-0.2.zip](downloads/Masa-0.2.zip)

> [!WARNING]
> **Bilinen sorun · v0.2.0**
>
> Aynı masaüstünde **⌘ Tab** ile uygulama değiştirirken veya izleme dörtgeninde sağa sola kaydırarak **tam ekran uygulamalar arasında geçerken** filtre bir anlığına kaybolabilir. Ekran kısa süreliğine daha parlak görünebilir. Geçiş tamamlandığında filtre kendiliğinden geri gelir.

<p align="center">
  <img src="docs/Masa.png" width="440" alt="Masa panelinde Kâğıt tonu, yüzde 65 yoğunluk ve yüzde 25 dokuyla sönümlü salınım önizlemesi">
</p>

## Kullanım

1. [Masa-0.2.zip](downloads/Masa-0.2.zip) dosyasını indirip açın. İçindeki `Masa.app` uygulamasını çalıştırın. Uygulama yerel olarak imzalanmıştır. Apple noter onayı yoktur.
2. Menü çubuğundaki **𝓜** simgesine tıklayın. Tonu seçin, **Yoğunluk** ve **Doku** ayarlarını önizlemede deneyin.
3. **Filtreyi aç** düğmesi ayarları bağlı ekranlara uygular. **Esc** ile paneli gizleyebilirsiniz. Simgeye sağ tıklamak filtreyi açar veya kapatır.

Masa her açılışta filtre kapalı olarak başlar. Varsayılan ayarlar Kâğıt, %65 yoğunluk ve %25 dokudur. Ayarlar yalnızca uygulama çalışırken bellekte tutulur.

## Nasıl çalışır?

Masa her ekranda fare tıklamalarını alttaki uygulamaya geçiren saydam bir katman kullanır. Ekran görüntüsü almaz, etkin uygulamaların adlarını kaydetmez ve ağ bağlantısı kurmaz. Renk profilini ve donanım parlaklığını değiştirmez. Renk doğruluğu gerektiren işler için filtreyi kapatabilirsiniz.

v0.2.0, ekran düzeni yenilendiğinde mevcut katmanları korur. Masa, uygulama veya masaüstü değiştiğinde bu katmanların görünürlüğünü kontrol eder.

## Kaynaktan derleme

Mac’te Xcode Command Line Tools kuruluysa depo kökünde şu komutu çalıştırın.

```sh
bash Kaynak/build.sh
```

Komut `Masa.app` oluşturur. Aynı adlı uygulama varsa farklı bir çıktı yolu seçin.

```sh
bash Kaynak/build.sh "$PWD/Masa-yerel.app"
```

[Dizgi.pdf](Kaynak/Dizgi.pdf) depoya dahildir. Yalnızca [Dizgi.tex](Kaynak/Dizgi.tex) dosyasını düzenlerseniz PDF’yi Tectonic ile yeniden oluşturmanız gerekir.

```sh
tectonic -o Kaynak Kaynak/Dizgi.tex
```

## Test

Aşağıdaki test, masaüstüne filtre uygulamadan paneli ve iki ekranlı bir düzeni sınar. Ekran listesi 1.000 kez yenilendiğinde ve 334 kez geçici olarak boş geldiğinde katmanların korunduğunu denetler. Geçiş animasyonunun her karesini ölçmez.

```sh
OUT="$(mktemp -d)"
xcrun swiftc -swift-version 5 -parse-as-library \
  Kaynak/Filter.swift Kaynak/Panel.swift Tests/Check.swift -o "$OUT/check"
"$OUT/check" Kaynak/Dizgi.pdf "$OUT"
```
