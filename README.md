<p align="center"><img src="docs/icon.png" width="128" alt="Disk Haritası simgesi"></p>

<h1 align="center">Disk Haritası</h1>

<p align="center">
macOS için disk alanı analizi, kopya dosya bulucu ve güvenli temizlik aracı.<br>
SwiftUI ile yazılmıştır; Xcode gerektirmez, tamamen yerel çalışır, hiçbir veriyi dışarı göndermez.
</p>

---

## Özellikler

- **Klasör haritası** — Seçilen klasörün (veya tüm diskin) içeriğini halka grafik ve sıralı listeyle gösterir; klasörlere çift tıklayarak inilir, üstteki yol çubuğuyla geri çıkılır.
- **Gerçek disk kullanımı** — Boyutlar APFS'in ayırdığı gerçek alana göre hesaplanır. Sabit bağlantılar (hard link), APFS ayna yolları (`/System/Volumes/Data`, `/.nofollow`) ve firmlink'ler bir kez sayılır; 256 GB'lık bir diskte 500+ GB görmek gibi hatalar olmaz.
- **Disk özeti** — Diskin tamamı birimlere ayrılır: kullanıcı verisi, macOS sistemi, Preboot, VM (takas), Recovery, Google Drive'ın bu Mac'te tuttuğu kısım ve boş alan.
- **Dosya türleri** — Alanı video, fotoğraf, müzik, belge, arşiv, uygulama, geliştirici dosyaları ve diğer olarak ayırır; her türün en büyük 50 dosyasını listeler.
- **En büyük dosyalar** — Diskteki en büyük 200 dosya, aranabilir liste halinde.
- **Kopya dosyalar** — Aynı içeriğe sahip dosyaları bulur (boyut → baş/son özet → tam SHA-256). Akıllı seçim her grupta en eski dosyayı korur; seçilenler Çöp Sepeti'ne taşınır.
- **Google Drive ayrı** — Drive klasörü ana taramaya karışmaz, kendi bölümünde taranır. Yalnızca bulutta duran dosyalar okunmaz (okumak indirmeyi tetiklerdi); Drive kopyaları ad + boyuta göre bulunur.
- **Güvenli temizlik** — Yalnızca yeniden oluşturulabilen dosyaları önerir (önbellekler, eski günlükler, Xcode artıkları, indirilen kurulum dosyaları…). Sistem dosyalarına dokunmaz, yönetici şifresi istemez.
- **Son tarama saklanır** — Uygulamayı kapatıp açınca son sonuçlar geri gelir; yeni tarama eskisinin üzerine yazar.

## Gereksinimler

- macOS 14 (Sonoma) veya üzeri
- Apple silicon (M1 ve sonrası) Mac — Intel için aşağıdaki "Kaynaktan derleme" bölümüne bakın
- Derlemek için yalnızca **Xcode Command Line Tools** (`xcode-select --install`)

## Kurulum

### Hazır sürümden

1. [Releases](../../releases) sayfasından `DiskHaritasi.dmg` dosyasını indirin.
2. Açın ve **Disk Haritası**'nı **Uygulamalar** klasörüne sürükleyin.
3. Uygulama Apple'a kayıtlı bir geliştirici imzası taşımadığı için ilk açılışta macOS uyarı verir. Bir kez şunu yapın:
   - Uygulamaya **sağ tıklayın → Aç → Aç**, ya da
   - **Sistem Ayarları → Gizlilik ve Güvenlik** sayfasının altındaki **Yine de Aç** düğmesine basın.

   Hâlâ açılmıyorsa Terminal'de:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/Disk Haritası.app"
   ```

### Kaynaktan derleme

```bash
git clone https://github.com/kucuker/disk-haritasi.git
cd disk-haritasi
./build.sh
```

Çıktılar `build/` klasörüne yazılır: `Disk Haritası.app` ve `DiskHaritasi.dmg`. Uygulamayı kurmak için:

```bash
cp -R "build/Disk Haritası.app" /Applications/
```

Derleme, betiği çalıştıran Mac'in mimarisi için yapılır (Apple silicon'da `arm64`, Intel'de `x86_64`).

## İlk açılış: Tam Disk Erişimi

macOS; Masaüstü, Belgeler, İndirilenler, Mail, Safari gibi klasörler için ayrı ayrı izin ister. Tüm diski taramak istiyorsanız her seferinde izin sorulmaması için **bir kez** Tam Disk Erişimi verin:

1. Uygulamanın kenar çubuğundaki izin satırına veya hoş geldin ekranındaki **Tam Disk Erişimi Ver** düğmesine tıklayın.
2. Açılan **Sistem Ayarları → Gizlilik ve Güvenlik → Tam Disk Erişimi** listesinde **Disk Haritası**'nı açın.
3. Uygulamayı kapatıp yeniden açın.

İzin vermeden de kullanabilirsiniz; bu durumda korunan klasörler ya atlanır ya da macOS tek tek sorar. Uygulama, verilen izni kendisi kontrol eder ve kenar çubuğunda **Açık / Kapalı** olarak gösterir.

## Kullanım

### Tarama

- **Klasör Seç (⌘O)** ile istediğiniz klasörü, ya da hoş geldin ekranından **Macintosh HD**'yi seçin.
- Tarama sırasında sayaç ve o an okunan klasör görünür; **Durdur** ile iptal edebilirsiniz.
- **Yeniden Tara (⌘R)** son taranan klasörü baştan tarar.
- Son tarama otomatik kaydedilir ve uygulama açılışında geri yüklenir. Genel Bakış'ta "Son tarama: …" tarihi görünür; disk çok değiştiyse yeniden tarayın.

### Genel Bakış

- Üstte toplam boyut, dosya/klasör sayısı, en büyük öğe ve kopyalardan boşa giden alan.
- **Halka grafik**: bulunduğunuz klasörün en büyük 7 öğesi + "Diğer". Bir dilime tıklayınca o klasöre girilir.
- **İçerik listesi**: tüm alt klasörler ve 1 MB üstü dosyalar, büyükten küçüğe. 1 MB altı dosyalar tek satırda toplanır.
- Bir satıra **sağ tıklayarak** Finder'da gösterebilir veya açabilirsiniz.
- Diskin kökü (`/`) tarandığında **Disk özeti** kartı da çıkar.

### Dosya Türleri ve En Büyük Dosyalar

- Renkli çubuk ve kutucuklar alanın türlere göre dağılımını gösterir; bir türe tıklayınca o türün en büyük dosyaları listelenir.
- **En Büyük Dosyalar** bölümünde arama kutusuyla ada veya klasöre göre süzebilirsiniz. Bir dosyaya çift tıklamak onu Finder'da gösterir.

### Kopya Dosyalar

1. **En küçük boyut** seçin (önerilen: 100 KB). Çok küçük değerler listeyi yüz binlerce gruba şişirir.
2. **Kopyaları Bul**'a basın. Önce boyuta göre aday bulunur, sonra dosyaların başı/sonu, en son tamamı karşılaştırılır; yalnızca birebir aynı içerikler eşleşir.
3. **Akıllı seç** her grupta en eski dosyayı bırakıp diğerlerini seçer. İsterseniz tek tek işaretleyin.
4. **Seçilenleri Çöpe Taşı** — dosyalar Çöp Sepeti'ne gider, geri alınabilir. Her grupta en az bir dosya her zaman kalır.

Uygulama paketlerinin (`.app`, `.framework`), sistem klasörlerinin (`/System`, `/usr`, `/private`) ve proje bağımlılıklarının (`node_modules`, `.git`, `site-packages`) içindeki kopyalar **listelenmez**: bunları silmek uygulamaları ve projeleri bozar.

### Google Drive

- Google Drive for desktop kuruluysa (`~/Library/CloudStorage/GoogleDrive-…`) kenar çubuğunda **Google Drive** bölümü çıkar.
- Drive taraması bulutta duran dosyaları **indirmez**; hangi dosyaların Mac'te yer kapladığını ayrı gösterir.
- Drive'daki olası kopyalar ad + boyut eşleşmesiyle bulunur ("Kopya", "Copy of", "(1)" gibi ekler yok sayılır). İçerik okunmadığından bunlar "olası" kopyadır; silmeden önce kontrol edin.

### Temizlik

1. **Analiz Et**'e basın. Bulunanlar iki grupta listelenir:
   - **Güvenli — yeniden oluşturulur**: silinince uygulamaların kendiliğinden yeniden oluşturduğu dosyalar (çoğu varsayılan olarak seçili).
   - **Gözden geçir — karar senin**: silinmesi zararsız ama içeriğine bakmak isteyebileceğiniz dosyalar (ör. İndirilenler'deki `.dmg`/`.pkg`, eski iPhone yedekleri). Varsayılan olarak seçili değildir.
2. Satırların yanındaki onay kutularıyla seçimi düzenleyin, **Seçilenleri Temizle**'ye basın ve onaylayın.
3. Dosyalar **Çöp Sepeti'ne taşınır**. Yer açmak için ardından çıkan **Çöp Sepeti'ni Boşalt** düğmesini kullanın (bu adım geri alınamaz ve ayrıca onay ister).

| Kaynak | Ne yapılır |
|---|---|
| `~/Library/Caches` (5 MB üstü) | Çöp Sepeti'ne taşınır; **çalışan uygulamaların önbelleği atlanır** |
| Homebrew, npm, pip önbellekleri | Aracın kendi komutuyla temizlenir (`brew cleanup`, `npm cache clean`, `pip cache purge`) |
| `~/Library/Logs` (30 günden eski) | Çöp Sepeti'ne taşınır |
| Xcode DerivedData, simülatör önbellekleri | Çöp Sepeti'ne taşınır |
| iOS DeviceSupport (eski iOS sürümleri için hata ayıklama dosyaları) | Gözden geçir grubunda |
| İndirilenler'deki kurulum dosyaları (`.dmg`, `.pkg`, `.iso`, `.xip`) | Gözden geçir grubunda |
| `~/.cache` | Gözden geçir grubunda |
| iPhone/iPad yedekleri | Gözden geçir grubunda |

**Asla dokunulmayanlar:** `/System`, `/Library`, `/usr`, Preboot/Recovery/VM birimleri, uygulamaların kendisi, belgeleriniz, fotoğraf kütüphaneleri, iCloud/Drive içerikleri. Uygulama yalnızca izin verilen kök klasörlerin içinde işlem yapar, sembolik bağlantıları izlemez ve `sudo` kullanmaz.

Her işlem `~/Library/Logs/DiskHaritasi/temizlik.log` dosyasına yazılır (Temizlik ekranındaki **Kayıt** düğmesi).

## Sık sorulanlar

**Preboot neden 6–12 GB?**
Apple silicon Mac'lerde macOS'un ortak sistem kitaplıkları (cryptex), Safari ve Rosetta 2 önbellekleri Preboot biriminde durur. Bu boyut normaldir ve güvenle küçültülemez. 14 GB'ı aşıyorsa genellikle indirilmiş ama kurulmamış bir macOS güncellemesi vardır; güncelleme kurulunca küçülür.

**Tarama neden diskin dolu alanından az gösteriyor?**
Klasör taraması yalnızca dosyaları sayar. Sistem birimi, Preboot, Recovery, VM ve APFS anlık görüntüleri (snapshot) klasör olarak görünmez; bunları **Disk özeti** kartında bulabilirsiniz.

**Finder'da Göster bazen başka klasör açıyor.**
Dosya son taramadan sonra silinmiş veya taşınmışsa uygulama bunu söyler ve en yakın var olan klasörü açar. Gizli klasörlerdeki dosyaları Finder'da görmek için **⌘⇧.** (Cmd+Shift+nokta) ile gizli dosyaları gösterin.

**Verilerim nerede tutuluyor?**
Son tarama, Drive taraması ve kopya sonuçları `~/Library/Application Support/Disk Haritası/` altında sıkıştırılmış olarak saklanır. Uygulama internete bağlanmaz.

## Proje yapısı

```
build.sh                 Derleme, simge, imzalama ve DMG
Resources/Info.plist     Uygulama bilgileri
Resources/make_icon.swift Simgeyi çizer
Sources/
  App.swift              Giriş noktası, pencere, kenar çubuğu, hoş geldin ekranı
  AppModel.swift         Uygulama durumu, tarama/kopya iş akışları, izin kontrolü
  Model.swift            Dosya türleri, klasör ağacı, tarayıcı
  Duplicates.swift       Kopya bulma (boyut → kısmi özet → SHA-256)
  Persistence.swift      Son taramayı sıkıştırılmış ikili biçimde saklama
  DiskVolumes.swift      APFS birimleri ve disk özeti
  Cleanup.swift          Temizlik adayları ve güvenli yürütücü
  *View.swift            Ekranlar
  Theme.swift            Renkler, kartlar, çubuk grafik bileşeni
```

Komut satırından açılış seçenekleri (geliştirme için): `--scan <klasör>`, `--section <overview|types|largest|duplicates|cleanup|drive>`, `--find-dups`.

## Lisans

[MIT](LICENSE) — özgürce kullanabilir, değiştirebilir ve dağıtabilirsiniz. Yazılım "olduğu gibi" sunulur; dosya silme işlemlerinden önce seçimlerinizi kontrol edin.
