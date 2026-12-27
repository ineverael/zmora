using Zmora.Testy;

Console.OutputEncoding = System.Text.Encoding.UTF8;
if (Environment.GetEnvironmentVariable("ZMORA_UDAWANY") != null) { AsystentTest.Pretend(args); return; }
// A name of a part runs only that part.
if (args is ["montaz"]) { ProjektTest.Cutting(); return; }
if (args is ["obraz"]) { ObrazTest.Rules(); ObrazTest.Drawn(); return; }
if (args is ["film"]) { FilmTest.Run(); return; }
if (args is ["zdjecie"]) { ZdjecieTest.Run(); return; }
if (args is ["usuwanie"]) { UsuwanieTest.Run(); return; }
if (args is ["plynnie"]) { PlynnieTest.Run(); return; }
if (args is ["porzadki"]) { PorzadkiTest.Run(); return; }
if (args is ["eksport"]) { EksportTest.Run(); return; }
if (args is ["glos"]) { GlosTest.Run(); return; }
if (args is ["dzwieki"]) { DzwiekiTest.Run(); return; }
if (args is ["jezyk"]) { JezykTest.Run(); return; }
if (args is ["asystent"]) { AsystentTest.Run(); return; }
if (args is ["rytm"]) { RytmTest.Run(); return; }
if (args is ["sledzenie"]) { SledzenieTest.Run(); return; }
if (args is ["osoba"]) { OsobaTest.Run(); return; }
if (args is ["stabilizacja"]) { StabilizacjaTest.Run(); return; }
if (args is ["zyroskop"]) { ZyroskopTest.Run(); return; }
if (args is ["presety"]) { PresetyTest.Run(); return; }
KolorTest.Run();
PresetyTest.Run();
ProjektTest.Cutting();
ObrazTest.Rules();
ObrazTest.Drawn();
ZyroskopTest.Run();
StabilizacjaTest.Run();
OsobaTest.Run();
SledzenieTest.Run();
RytmTest.Run();
FilmTest.Run();
ZdjecieTest.Run();
GlosTest.Run();
EksportTest.Run();
PlynnieTest.Run();
UsuwanieTest.Run();
PorzadkiTest.Run();
DzwiekiTest.Run();
JezykTest.Run();
AsystentTest.Run();
