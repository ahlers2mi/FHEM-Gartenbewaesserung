#!/usr/bin/env perl
# Szenario-Tests fuer 98_Gartenbewaesserung gegen die FHEM-Attrappe.
use strict; use warnings;
use FindBin;
use lib $FindBin::Bin;   # FhemStub.pm liegt neben dieser Datei
use FhemStub;

my $MODULE = $ARGV[0] or die "Aufruf: run.pl <pfad/98_Gartenbewaesserung.pm>\n";
our (%defs, %attr);
my ($ok, $fail) = (0, 0);

sub is {
    my ($got, $want, $what) = @_;
    $got = "(undef)" if(!defined($got));
    if("$got" eq "$want") { $ok++;  printf("    ok    %-46s = %s\n", $what, $got) }
    else { $fail++; printf("  FAIL    %-46s = %s (erwartet %s)\n", $what, $got, $want) }
}
sub ok_true {
    my ($c, $what) = @_;
    # Falle, die einmal zugeschlagen hat: ok_true($x =~ /y/, "text").
    # Ein FEHLGESCHLAGENER Match liefert im Listenkontext die leere Liste, nicht
    # 0 - die Argumentliste schrumpft auf einen Eintrag, der Text rutscht auf
    # $c, und ein nichtleerer Text ist wahr. Die Zusicherung wird also gruen,
    # genau wenn sie rot sein muesste, und faellt nur durch den fehlenden Text
    # auf. Ein Test, der nicht rot werden kann, ist wertlos - deshalb hier ein
    # harter Abbruch statt einer stillen Gruenmeldung. Aufrufer: !!(...) setzen.
    die "ok_true ohne Text aufgerufen - Bedingung im Listenkontext verschluckt? "
        . "Match-Bedingungen als !!(\$x =~ /y/) schreiben.\n" if(!defined($what));
    $c ? ($ok++, printf("    ok    %s\n", $what))
       : ($fail++, printf("  FAIL    %s\n", $what));
}

# --- Testanlage: Attrappen fuer alle Aktoren und Sensoren -------------------
sub dev { my ($n,$s)=@_; $defs{$n} = { NAME=>$n, TYPE=>"dummy", STATE=>$s//"off", READINGS=>{} }; }
sub setr { my ($n,$r,$v)=@_; main::readingsSingleUpdate($defs{$n}, $r, $v, 1) }

sub build {
    my (%o) = @_;
    %defs = (); %attr = (); @main::TIMERS = (); @main::EVENTS = (); @main::LOG = ();
    dev("relais");                       # traegt POWER1..POWER10
    dev("pumpe"); dev("sens");
    setr("relais", "POWER$_", "OFF") for (1..10);
    setr("sens", "barrelFull", "no");
    setr("sens", "barrelEmpty", "no");
    setr("sens", "ibcFull", "no");
    setr("sens", "ibcEmpty", "no");
    setr("sens", "stadtwasser", $o{mains} // "off");

    # Relais, die schon VOR dem Define an sind - simuliert einen Neustart
    # mitten im Betrieb.
    setr("relais", $_, "ON") for @{$o{relaysOn} || []};

    my $h = { NAME=>"bw", TYPE=>"Gartenbewaesserung", READINGS=>{}, HELPER=>{} };
    $defs{bw} = $h;
    my %a = (
        activeValves => "1,2,3",
        valve1Device => "relais:POWER1", valve1Duration => 10, valve1Name => "Magnolie",
        valve2Device => "relais:POWER4", valve2Duration => 20, valve2Name => "Weg Anbau",
        valve3Device => "relais:POWER3", valve3Duration => 11, valve3Name => "Pool",
        pumpDevice => "relais:POWER8", pumpStartDelay => -3, pumpMaxRuntime => 20,
        ibcFillValveDevice => "relais:POWER6", ibcToBarrelValveDevice => "relais:POWER5",
        ibcToBarrelDuration => 14,
        barrelFullSensorDevice => "sens:barrelFull",   barrelFullSensorActiveValue => "yes",
        barrelEmptySensorDevice => "sens:barrelEmpty", barrelEmptySensorActiveValue => "yes",
        ibcFullSensorDevice => "sens:ibcFull", ibcEmptySensorDevice => "sens:ibcEmpty",
        mainsSupplyDevice => "sens:stadtwasser",
        barrelUsableVolume => 148, barrelFloatLevel => 81, ibcUsableVolume => 2000,
        barrelFillThreshold => 30, barrelFillDuration => 20, barrelFillTimeout => 12,
        wateringPauseInterval => 8, wateringPauseDuration => 20,
        switchOnValue => "ON", switchOffValue => "OFF",
        valve1Flow_lpm => 18.5, valve2Flow_lpm => 14.2, valve3Flow_lpm => 15,
        ibcFillFlow_lpm => 34.2, ibcToBarrelFlow_lpm => 12.2, mainsFillFlow_lpm => 4.4,
        %{$o{attr} || {}},
    );
    $attr{bw} = \%a;
    Gartenbewaesserung_Define($h, "bw Gartenbewaesserung");
    # Die Foerderraten liest das Modul als READING (es lernt sie), nicht als Attribut.
    main::readingsSingleUpdate($h, "ibcFillFlow_lpm", 34.2, 0);
    main::readingsSingleUpdate($h, "ibcToBarrelFlow_lpm", 12.2, 0);
    main::advance(10);
    return $h;
}
sub relay { return main::ReadingsVal("relais", $_[0], "?") }
sub rd    { return main::ReadingsVal("bw", $_[0], "(fehlt)") }
sub sens  { my ($r,$v)=@_; setr("sens",$r,$v);
            Gartenbewaesserung_Notify($defs{bw}, $defs{sens}) if(defined(&Gartenbewaesserung_Notify)); }

# Modul laden. Nicht per require: das Modul laeuft unter "use strict" und
# erwartet die FHEM-Globals als bereits deklariert. Also Quelle lesen, eine
# use-vars-Praeambel davorsetzen und im Paket main auswerten - genau wie es
# fhem.pl beim Einlesen der Module tut.
{
    open(my $fh, "<", $MODULE) or die "$MODULE: $!\n";
    my $src = do { local $/; <$fh> };
    close($fh);
    my $pre = 'package main; use vars qw(%defs %attr %modules %data %cmds %intAt '
            . '$init_done $reread_active $readingFnAttributes);' . "\n";
    local $SIG{__WARN__} = sub {};
    eval $pre . $src . "\n1;\n" or die "Modul laesst sich nicht laden: $@\n";
}
Gartenbewaesserung_Initialize($main::modules{Gartenbewaesserung} = {});

print "\n";

# ---------------------------------------------------------------- Szenarien
sub scenario { printf("\n%s\n", $_[0]) }
sub guarded {                       # Rekursionen abfangen statt den Rechner zu fluten
    my ($what, $code) = @_;
    my $err = "";
    eval { local $SIG{ALRM} = sub { die "HAENGT: $what kehrt nicht zurueck\n" };
           alarm 5; $code->(); alarm 0; 1 } or $err = $@;
    alarm 0;
    $err ? do { $fail++; print "  FAIL    $err" } : do { $ok++; print "    ok    $what kehrt zurueck\n" };
    return !$err;
}

scenario("A  Endlosrekursion ohne barrelFillValveDevice (Regression 22.08.2026)");
{
    my $h = build();
    main::readingsSingleUpdate($h, "barrelLevel", 20, 1);
    guarded("StartWatering", sub { Gartenbewaesserung_StartWatering($h); main::advance(60) });
    my $n = grep { /Barrel level low, filling before valve/ } @main::LOG;
    ok_true($n <= 3, "hoechstens 3x 'Barrel level low' (war: $n)");
    is(relay("POWER1"), "ON", "Ventil 1 laeuft trotzdem");
}

scenario("B  Vollstaendiger Zyklus mit Wasser: alle drei Kreise, in der richtigen Reihenfolge");
{
    my $h = build();
    main::readingsSingleUpdate($h, "barrelLevel", 100, 1);
    main::readingsSingleUpdate($h, "barrelLevel_l", 148, 1);
    sens("barrelFull", "yes");                     # Fass voll -> keine Pause noetig
    Gartenbewaesserung_StartWatering($h);
    my @seen;
    for (1..120) {                                  # 120 x 30 s = eine Stunde
        main::advance(30);
        my $v = rd("currentValve");
        push @seen, $v if($v =~ /^\d+$/ && (!@seen || $seen[-1] ne $v));
    }
    is(join(",", @seen), "1,2,3", "Reihenfolge der Kreise");
    is(rd("state"), "idle", "Zyklus beendet");
    ok_true(rd("lastWatering") ne "(fehlt)", "lastWatering wurde gesetzt");
    is(relay("POWER8"), "OFF", "Pumpe ist aus");
}

scenario("C  Volles Fass: Nachfuellpause entfaellt, es wird weitergegossen (v1.0.62)");
{
    my $h = build();
    main::readingsSingleUpdate($h, "barrelLevel", 100, 1);
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartWatering($h);
    main::advance(9 * 60);                          # ueber den 8-Minuten-Punkt hinaus
    is(rd("pauseActive"), "no", "keine Pause trotz abgelaufenem Intervall");
    is(relay("POWER5"), "OFF", "IBC-Ventil bleibt zu");
    ok_true((grep { /skipping the refill pause/ } @main::LOG) > 0, "Log nennt den uebersprungenen Grund");
}

scenario("D  Nachlauf in ein volles Fass wird vom Waechter gestoppt (v1.0.62)");
{
    my $h = build();
    sens("barrelFull", "yes");                      # Fass ist VOR dem Oeffnen schon voll
    $h->{HELPER}{pauseActive} = 1;
    $h->{HELPER}{pauseSource} = "ibc";
    Gartenbewaesserung_SwitchDevice("bw", "relais:POWER5", "on");
    Gartenbewaesserung_NoteIbcToBarrelStart($h);
    is(relay("POWER5"), "ON", "Ventil ist offen");
    main::advance(60);                              # Waechter guckt nach 5 s
    is(relay("POWER5"), "OFF", "Waechter hat nach spaetestens 60 s zugemacht");
}

scenario("E  Stadtwasser hebt den Fuellstand, gedeckelt auf barrelFloatLevel (v1.0.63)");
{
    my $h = build(mains => "on");
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    main::advance(60);                              # erster Takt setzt nur den Anker
    main::advance(5 * 60);
    my $a = rd("barrelLevel_l");
    main::advance(10 * 60);
    my $b = rd("barrelLevel_l");
    # Steigung statt Absolutwert: der Rundungsfehler haeufte sich frueher an und
    # machte aus 4,4 l/min sichtbare 4,0. Zehn Minuten muessen 44 l bringen.
    ok_true(($b - $a) >= 43 && ($b - $a) <= 45,
            "10 weitere Minuten bringen 44 l, nicht 40 (ist: " . ($b - $a) . ")");
    main::advance(60 * 60);
    is(rd("barrelLevel_l"), 81, "gedeckelt auf die Schwimmerhoehe");
}

scenario("F  mainsFillIbc dreht Runden bis zum Ziel (v1.0.64)");
{
    my $h = build(mains => "on");
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    Gartenbewaesserung_SetIbcLevel($h, 0, "test", 1);
    my $r = Gartenbewaesserung_MainsFillIbcStart($h, "150");
    is(rd("mainsFillIbcTarget"), 150, "Ziel uebernommen");
    for (1..200) {
        main::advance(30);
        # Pumpe an -> Fass laeuft leer, Sensor meldet das
        if(relay("POWER8") eq "ON" && main::ReadingsVal("sens","barrelEmpty","no") eq "no") {
            main::advance(150);
            sens("barrelEmpty", "yes"); sens("barrelEmpty", "no");
        }
        last if(rd("mainsFillIbcTarget") eq "0");
    }
    is(rd("mainsFillIbcTarget"), 0, "Auftrag beendet");
    is(rd("mainsFillIbcState"), "done", "Grund: Ziel erreicht");
    ok_true(rd("mainsFillIbcDone") >= 150, "mindestens 150 l gebucht (ist: " . rd("mainsFillIbcDone") . ")");
    if($ENV{DEBUG}) { print "      | $_\n" for grep { !/^[45]:/ } @main::LOG[-40..-1] }
}

scenario("G  Offenes Ventil wird vor dem Lernen abgerechnet (v1.0.62)");
{
    my $h = build();
    main::readingsSingleUpdate($h, "barrelLevel", 100, 1);
    sens("barrelFull", "yes");                      # setzt den Lern-Anker
    Gartenbewaesserung_StartWatering($h);
    main::advance(7 * 60);                          # Kreis 1 laeuft noch
    is(rd("currentValve"), 1, "Kreis 1 laeuft");
    sens("barrelEmpty", "yes");                     # Fass leer WAEHREND Ventil 1 offen
    my $learned = rd("valve1Flow_lpm");
    ok_true($learned > 5 && $learned < 40,
            "gelernte Rate plausibel, nicht 148/kurz (ist: $learned)");
}

scenario("H  Neustart mitten im Pumpen: verwaiste Aktoren werden abgeschaltet (v1.0.68)");
{
    # Pumpe und Fass->IBC-Ventil waren vor dem Neustart an, das Reading ebenso.
    my $h = build(mains => "on", relaysOn => ["POWER6", "POWER8"]);
    is(relay("POWER8"), "OFF", "Pumpe abgeschaltet");
    is(relay("POWER6"), "OFF", "Fass->IBC-Ventil abgeschaltet");
    ok_true(rd("orphanShutdown") ne "(fehlt)", "orphanShutdown protokolliert");
    ok_true((grep { /were still switched on after the restart/ } @main::LOG) > 0,
            "Log nennt den Grund deutlich");
}

scenario("I  Ohne Waisen passiert nichts");
{
    my $h = build(mains => "on");
    is(rd("orphanShutdown"), "(fehlt)", "kein orphanShutdown ohne Anlass");
}

scenario("J  Foerderrate nur als ATTRIBUT gesetzt, Reading fehlt (v1.0.69)");
{
    my $h = build(attr => { ibcToBarrelFlow_lpm => 12.2 });
    # bewusst KEIN Reading setzen - genau die Lage vom 23.08.
    main::readingsSingleUpdate($h, "ibcToBarrelFlow_lpm", "", 0);
    delete $h->{READINGS}{ibcToBarrelFlow_lpm};
    is(Gartenbewaesserung_FlowRate($h, "ibcToBarrelFlow_lpm"), 12.2, "Attribut greift");

    # und das Reading schlaegt das Attribut, wenn es da ist
    main::readingsSingleUpdate($h, "ibcToBarrelFlow_lpm", 14.3, 0);
    is(Gartenbewaesserung_FlowRate($h, "ibcToBarrelFlow_lpm"), 14.3, "Reading hat Vorrang");

    # Achtung: der Standardaufbau SETZT das Attribut - fuer diesen Fall leeren.
    my $leer = build(attr => { ibcToBarrelFlow_lpm => "" });
    delete $leer->{READINGS}{ibcToBarrelFlow_lpm};
    is(Gartenbewaesserung_FlowRate($leer, "ibcToBarrelFlow_lpm"), 0, "ohne beides: 0, nichts erfunden");
}

scenario("K  Manuelles startIBCtoBarrel wird abgerechnet (v1.0.70)");
{
    my $h = build();
    Gartenbewaesserung_SetIbcLevel($h, 400, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 100, "test", 1);
    Gartenbewaesserung_StartIBCtoBarrel($h);
    is(relay("POWER5"), "ON", "Ventil offen");
    main::advance(5 * 60);
    sens("barrelFull", "yes");                       # Fass wird voll -> Ende

    is(rd("lastIbcToBarrelEnd"), "barrelFull", "Ende protokolliert");
    ok_true(rd("lastIbcToBarrelDuration") >= 4.9 && rd("lastIbcToBarrelDuration") <= 5.2,
            "Dauer ~5 min (ist: " . rd("lastIbcToBarrelDuration") . ")");
    # Die Rate haette 5 min x 12,2 = 61 l ergeben. Ins Fass passen aber nur
    # 148 - 100 = 48 l, und waehrend eines Transfers giesst nichts. Bis v1.0.73
    # wurden die 61 gebucht - 13 l, die es nie gab. Seit v1.0.74 deckelt die
    # Buchung am Fassmass.
    ok_true(rd("ibcLevel_l") >= 348 && rd("ibcLevel_l") <= 356,
            "IBC von 400 auf ~352 gebucht, am Kopfraum gedeckelt (ist: "
            . rd("ibcLevel_l") . ")");
}

scenario("L  Manueller Transfer in ein volles Fass: Waechter greift (v1.0.70)");
{
    my $h = build();
    sens("barrelFull", "yes");                       # schon voll VOR dem Start
    Gartenbewaesserung_StartIBCtoBarrel($h);
    is(relay("POWER5"), "ON", "Ventil geht erstmal auf");
    main::advance(60);
    is(relay("POWER5"), "OFF", "Waechter macht binnen 60 s zu");
}

scenario("M  Giessen, dann Rest abpumpen: keine falsche Giessrate (v1.0.71)");
{
    # wie am 23.08.: Pausenintervall aus, Kreis laeuft in einem Stueck durch
    my $h = build(attr => { wateringPauseInterval => 0 });
    sens("barrelFull", "yes");                        # Anker, Taint geloescht
    Gartenbewaesserung_StartCircuit($h, 3);
    main::advance(11 * 60 + 30);                      # valve3Duration + Luft
    is(rd("currentValve"), "none", "Kreis 3 fertig");
    my $vorher = rd("valve3Flow_lpm");

    Gartenbewaesserung_StartIBCFill($h, 1);           # Rest hochpumpen
    main::advance(120);
    sens("barrelEmpty", "yes");                       # Pumpe macht das Fass leer

    is(rd("valve3Flow_lpm"), $vorher, "valve3Flow_lpm unveraendert, nichts Falsches gelernt");
    ok_true(rd("wateringFlow_lpm") eq "(fehlt)", "auch keine Sammelrate erfunden");
    ok_true(rd("lastIbcFillVolume_l") ne "(fehlt)", "der Pumpenlauf wird trotzdem verbucht");
}

scenario("N  Stadtwasser-Runde bei OFFENEM Hahn: Zulauf wird eingerechnet (v1.0.76)");
{
    # 81 l Schwimmerhoehe, 2:40 Laufzeit - aber der Hahn speist mit 4,4 l/min
    # weiter. Bewegt wurden also 81 + 4,4 x 2,667 = 92,7 l, und die Pumpe
    # schafft 92,7/2,667 = 34,8 l/min. Ohne den Zulauf-Term lernte das Modul
    # 30,3 und haette eine gesunde Pumpe fuer verschlissen gehalten.
    my $h = build(mains => "on");
    main::readingsSingleUpdate($h, "barrelLevel_l", 81, 0);
    Gartenbewaesserung_StartIBCFill($h, 1, 1);        # Schwimmerhoehe -> leer
    main::advance(160);                               # 2:40
    sens("barrelEmpty", "yes");

    my $vol = rd("lastIbcFillVolume_l");
    ok_true($vol >= 92 && $vol <= 94, "gebucht: 81 + Zulauf = 93 l (ist: $vol)");
    my $neu = rd("ibcFillFlow_lpm");
    # gemessen 34,8, gedaempft 0,7*34,2 + 0,3*34,8 = 34,4
    ok_true($neu > 34.2 && $neu < 34.7, "Rate bleibt oben: 34,2 -> $neu");
    is(rd("lastIbcFillRain_l"), 0, "nichts davon zaehlt als Regen");
}

scenario("N2 Dieselbe Runde bei ZUGEDREHTEM Hahn lernt die kleinere Rate (v1.0.76)");
{
    # Gegenprobe: ohne Zulauf sind es wirklich nur 81 l in 2:40 = 30,4 l/min.
    # Der Unterschied zwischen N und N2 ist genau die Zweideutigkeit, die aus
    # dem Log allein nicht aufzuloesen war.
    my $h = build(mains => "off");
    main::readingsSingleUpdate($h, "barrelLevel_l", 81, 0);
    Gartenbewaesserung_StartIBCFill($h, 1, 1);
    main::advance(160);
    sens("barrelEmpty", "yes");

    is(rd("lastIbcFillVolume_l"), 81, "gebucht: nur die Schwimmermenge");
    my $neu = rd("ibcFillFlow_lpm");
    ok_true($neu > 32.8 && $neu < 33.4, "Rate zieht nach unten: 34,2 -> $neu");
    is(rd("lastIbcFillRain_l"), 0, "und auch hier ist es kein Regen");
}

scenario("N3 Ein Wechsel am Stadtwasser kommt als Ereignis an (v1.0.76)");
{
    my $h = build(mains => "off");
    is(rd("mainsSupply"), "off", "Ausgangslage");
    sens("stadtwasser", "on");
    is(rd("mainsSupply"), "on", "Aufdrehen wird sofort uebernommen");
    sens("stadtwasser", "off");
    is(rd("mainsSupply"), "off", "Zudrehen ebenso");
}

scenario("O  Schwimmer-Lauf ohne Trockenlauf lernt nichts (v1.0.74)");
{
    # Vorzeitig beendet - die bewegte Menge ist unbekannt, also darf die Rate
    # sich nicht verbiegen. Ein Test, der sonst nur die Gutwetterseite prueft.
    my $h = build(mains => "on");
    main::readingsSingleUpdate($h, "barrelLevel_l", 81, 0);
    Gartenbewaesserung_StartIBCFill($h, 1, 1);
    main::advance(40);
    Gartenbewaesserung_StopIBCFill($h, "stopped by hand");

    is(rd("ibcFillFlow_lpm"), "34.2", "Rate unveraendert");
    ok_true(rd("lastIbcFillVolume_l") ne "81", "und die 81 werden nicht gebucht");
}

scenario("P  Leergelaufene Strecke: Buchung am Kopfraum gedeckelt (v1.0.74)");
{
    # Die Nacht zum 24.08.: Transferventil 20 min offen, IBC gibt nichts mehr
    # her, Ende auf maxDuration. 20,1 x 12,7 = 255 l wurden in ein 148-l-Fass
    # gebucht - dreimal hintereinander.
    my $h = build(attr => { ibcToBarrelDuration => 20 });
    Gartenbewaesserung_SetIbcLevel($h, 500, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    Gartenbewaesserung_StartIBCtoBarrel($h);
    main::advance(20 * 60 + 30);                      # laeuft in maxDuration

    # Der Dauer-Timer meldet "stopped", der Pausen-Pfad "maxDuration" - beiden
    # gemeinsam ist, dass der Fass-voll-Kontakt NIE kam. Genau das ist das
    # Kennzeichen eines Laufs, dessen Menge niemand gemessen hat.
    ok_true(rd("lastIbcToBarrelEnd") ne "barrelFull",
            "Kontakt nie erreicht (Ende: " . rd("lastIbcToBarrelEnd") . ")");
    my $gebucht = rd("lastIbcToBarrelVolume_l");
    ok_true($gebucht <= 148,
            "nie mehr als ins Fass passt (ist: $gebucht, Rate haette 244 ergeben)");
    ok_true(rd("ibcLevel_l") >= 352,
            "IBC hoechstens um ein Fass gesunken (ist: " . rd("ibcLevel_l") . ")");
}

scenario("Q  Regen in Wippenschritten verliert keinen Nachkommaanteil (v1.0.75)");
{
    # roofArea 45 x runoff 0.8 = 36 l/mm. Ein 0,2-mm-Kipp bringt 7,2 l.
    # Bis v1.0.74 wurde daraus jedes Mal 7 - 0,2 l je Kipp, immer nach unten.
    my $h = build(attr => { roofArea => 45, runoffCoefficient => 0.8 });
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    for my $i (1 .. 15) {                             # 15 Kippen = 3,0 mm = 108 l
        setr("sens", "regen_mm", sprintf("%.1f", $i * 0.2));
        Gartenbewaesserung_AdjustBarrelLevel($h, 0.2 * 45 * 0.8, "rain");
    }
    my $ist = rd("barrelLevel_l");
    # exakt 108; v1.0.74 kommt auf 105 (15 x 7)
    ok_true($ist >= 107 && $ist <= 109,
            "15 Kippen a 7,2 l ergeben 108 l (ist: $ist)");
}

scenario("R  Anker und Bruchteil zaehlen nicht doppelt (v1.0.75)");
{
    # MainsFillTick rechnet gegen einen Anker, AdjustBarrelLevel fuehrt jetzt den
    # Bruchteil mit. Wuerde der Tick den GERUNDETEN Stand lesen, kaeme der
    # Bruchteil zweimal an und das Fass stiege zu schnell.
    my $h = build(mains => "on", attr => { mainsFillFlow_lpm => 4.4 });
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    main::advance(60);                                # erster Takt setzt nur den Anker
    my $start = rd("barrelLevel_l");
    main::advance(10 * 60);
    my $zu = rd("barrelLevel_l") - $start;
    ok_true($zu >= 43 && $zu <= 45,
            "10 Minuten bringen 44 l, nicht mehr und nicht weniger (ist: $zu)");
}

scenario("S  Transfer aus leerem IBC erfindet kein Wasser (v1.0.77)");
{
    # 25.08., 05:07: Fass leer, Nachfuellen aus einem IBC, der auf 0 steht.
    # 20 min x Rate = 314 l, gedeckelt auf den Kopfraum 148 - und diese 148
    # wurden gebucht. Das Fass sprang auf 100 %, obwohl nichts ankam.
    my $h = build(attr => { ibcToBarrelDuration => 20 });
    Gartenbewaesserung_SetIbcLevel($h, 0, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    Gartenbewaesserung_StartIBCtoBarrel($h);
    main::advance(20 * 60 + 30);

    is(rd("barrelLevel_l"), 0, "Fass bleibt leer");
    is(rd("barrelLevel"), 0, "auch in Prozent");
    my $g = rd("lastIbcToBarrelVolume_l");
    ok_true($g eq "unknown" || $g == 0, "nichts gebucht (ist: $g)");
}

scenario("T  Teilvorrat wird nur bis zum Vorrat gebucht (v1.0.77)");
{
    # Gegenprobe: 40 l im IBC, die Rate wuerde 244 l hergeben. Gebucht werden
    # duerfen genau die 40 - nicht 0 und nicht 148.
    my $h = build(attr => { ibcToBarrelDuration => 20 });
    Gartenbewaesserung_SetIbcLevel($h, 40, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    Gartenbewaesserung_StartIBCtoBarrel($h);
    main::advance(20 * 60 + 30);

    is(rd("lastIbcToBarrelVolume_l"), 40, "genau der Vorrat");
    is(rd("barrelLevel_l"), 40, "und der steht im Fass");
    is(rd("ibcLevel_l"), 0, "IBC ist danach leer");
}

scenario("U  Leitungswasser-Zaehler laeuft nur bei offenem Ventil (v1.0.78)");
{
    # Hahn auf, Fass leer -> das Schwimmerventil steht offen, 4,4 l/min.
    my $h = build(mains => "on");
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    main::advance(60);                                # erster Takt setzt den Anker
    main::advance(10 * 60);
    my $a = rd("mainsDirect_total_l");
    ok_true($a >= 43 && $a <= 45, "10 min offen = 44 l (ist: $a)");

    # Fass auf Schwimmerhoehe -> Ventil zu, es darf nichts mehr dazukommen.
    Gartenbewaesserung_SetBarrelLevel($h, 81, "test", 1);
    main::advance(10 * 60);
    is(rd("mainsDirect_total_l"), $a, "bei vollem Schwimmer steht der Zaehler");

    # Hahn zu, Fass wieder leer -> ebenfalls nichts.
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    sens("stadtwasser", "off");
    main::advance(10 * 60);
    is(rd("mainsDirect_total_l"), $a, "bei zugedrehtem Hahn ebenso");
}

scenario("V  Zaehlt weiter, waehrend MainsFillTick aussetzt (v1.0.78)");
{
    # Der Grund, warum der Zaehler NEBEN MainsFillTick sitzt und nicht darin:
    # sobald ein Transport laeuft, steigt MainsFillTick aus - der Hahn fuellt
    # aber weiter. In der Nacht zum 25.08. waren das acht Nachfuellpausen.
    # Zugleich der Nachkomma-Test: bei 4,4 l/min wuerde ein Liter-Zaehler je
    # Minute 0,4 l wegrunden, ueber 60 Takte also 24 l von 264.
    my $h = build(mains => "on");
    $h->{HELPER}{watering} = 1;                       # MainsFillTick setzt aus
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    main::advance(60);                                # erster Takt setzt den Anker
    for (1 .. 60) { main::advance(60) }
    my $v = rd("mainsDirect_total_l");
    is(rd("barrelLevel_l"), 0, "MainsFillTick hat wirklich ausgesetzt");
    ok_true($v >= 263 && $v <= 265, "60 Minuten ergeben 264 l, nicht 240 (ist: $v)");
}

scenario("W  Schwimmer-Runde unterhalb der Schwimmerhoehe zaehlt nicht (v1.0.79)");
{
    # MainsFillIbcTick hat den Lauf gestartet, das Fass stand aber nur bei 40 l.
    # Bis v1.0.78 galt allein der Start durch den Tick als Nachweis - und der
    # entscheidet anhand von barrelLevel_l, das daneben liegen kann.
    my $h = build(mains => "on");
    main::readingsSingleUpdate($h, "barrelLevel_l", 40, 0);
    Gartenbewaesserung_StartIBCFill($h, 1, 1);
    main::advance(80);
    sens("barrelEmpty", "yes");

    is(rd("ibcFillFlow_lpm"), "34.2", "Rate unveraendert");
    ok_true(rd("lastIbcFillVolume_l") ne "81", "und die 81 werden nicht gebucht");
}

scenario("X  Ausreisser wird am Attribut gemessen, nicht am Reading (v1.0.79)");
{
    # Der Fall vom 25.08. um 10:17: Schwimmer-Runde in 61 Sekunden, also gut
    # 83 l/min. Steht das gelernte Reading schon auf 49,6, liess die alte
    # Bremse (2 x Reading = 99) den Wert durch - so kroch die Rate immer weiter.
    # Das Attribut bleibt bei 34,2 und haelt die Grenze fest.
    my $h = build(mains => "on");
    main::readingsSingleUpdate($h, "ibcFillFlow_lpm", 49.6, 0);
    main::readingsSingleUpdate($h, "barrelLevel_l", 81, 0);
    Gartenbewaesserung_StartIBCFill($h, 1, 1);
    main::advance(61);
    sens("barrelEmpty", "yes");

    is(rd("ibcFillFlow_lpm"), "49.6", "Rate bleibt stehen, statt weiter zu klettern");
}

scenario("Y  Zu kurzer Schwimmer-Lauf bucht nur Rate x Zeit (v1.0.80)");
{
    # Der Fall vom 27.08.: zehn Runden buchten je ~85 l, sechs davon liefen
    # unter 1,3 Minuten. Bei 34,2 l/min sind 1,2 min hoechstens 41 l - nicht 86.
    # Der IBC stand danach auf 874 statt auf etwa 494.
    my $h = build(mains => "on");
    Gartenbewaesserung_SetIbcLevel($h, 0, "test", 1);
    main::readingsSingleUpdate($h, "barrelLevel_l", 81, 0);
    Gartenbewaesserung_StartIBCFill($h, 1, 1);
    main::advance(72);                                # 1,2 min
    sens("barrelEmpty", "yes");

    my $g = rd("lastIbcFillVolume_l");
    ok_true($g >= 38 && $g <= 48, "gebucht werden ~41 l statt 86 (ist: $g)");
    ok_true(rd("ibcLevel_l") <= 48, "und nur die kommen im IBC an (ist: "
            . rd("ibcLevel_l") . ")");
    is(rd("ibcFillFlow_lpm"), "34.2", "aus einem gekappten Lauf wird nicht gelernt");
}

scenario("Z  Ein ausreichend langer Lauf bleibt ungekappt (v1.0.80)");
{
    # Gegenprobe: 2,4 min sind bei 34,2 l/min genau die Schwimmermenge. Hier
    # darf die Schranke nicht zuschlagen, sonst waere der Fix eine Verschlimm-
    # besserung und Szenario N gaebe es nicht mehr.
    my $h = build(mains => "on");
    Gartenbewaesserung_SetIbcLevel($h, 0, "test", 1);
    main::readingsSingleUpdate($h, "barrelLevel_l", 81, 0);
    Gartenbewaesserung_StartIBCFill($h, 1, 1);
    main::advance(160);                               # 2:40
    sens("barrelEmpty", "yes");

    my $g = rd("lastIbcFillVolume_l");
    ok_true($g >= 92 && $g <= 94, "volle Schwimmermenge plus Zulauf (ist: $g)");
    ok_true(rd("ibcFillFlow_lpm") > 34.2, "und die Rate lernt weiterhin");
}

scenario("AA Nach barrelEmpty springt das Fass nicht sofort wieder auf voll (v1.0.81)");
{
    # Der Kern des 874-l-Falls. Der Ticker laeuft 20 Minuten und haelt das Fass
    # auf Schwimmerhoehe. Dann leert die Pumpe es (barrelEmpty verankert auf 0).
    # Bis v1.0.80 rechnete der Ticker aus seinem ALTEN Anker weiter und setzte
    # den Stand im naechsten Takt in einem Schritt zurueck auf 81 - woraufhin
    # MainsFillIbcTick nach einer Minute die naechste Runde startete.
    my $h = build(mains => "on");
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    main::advance(25 * 60);                           # Ticker fuellt bis 81
    ok_true(rd("barrelLevel_l") >= 79, "Fass steht auf Schwimmerhoehe (ist: "
            . rd("barrelLevel_l") . ")");

    # Ueber den Pumpenweg leeren, nicht ueber ein Giess-Ereignis: nach einem
    # barrelEmpty beim Giessen laeuft sofort das Nachfuellen an, und dann setzt
    # MainsFillTick ohnehin aus. Der Fall vom 27.08. war eine Stadtwasser-Runde.
    # Kurz: der Lauf am 27.08. dauerte 33 Sekunden. Faellt kein Minutentakt
    # hinein, kommt MainsFillTick nie dazu, seinen Anker zu verwerfen - genau
    # das ist die Bedingung fuer den Fehler.
    Gartenbewaesserung_StartIBCFill($h, 1, 1);
    main::advance(33);
    sens("barrelEmpty", "yes");                       # Pumpe hat es geleert
    is(rd("barrelLevel_l"), 0, "auf 0 verankert");

    main::advance(70);                                # ein Takt spaeter
    my $l = rd("barrelLevel_l");
    ok_true($l <= 10, "nach einer Minute hoechstens ein paar Liter (ist: $l)");
}

scenario("BB Zu kurzer Transfer leer->voll lernt keine Schwerkraftrate (v1.0.82)");
{
    # Der Messzweig in NoteIbcToBarrelStop hatte als einziger keine Gegenprobe:
    # leeres Fass + Fass-voll-Kontakt = 148 l, egal wie kurz der Lauf war.
    # barrelEmpty ist aber keine Pegelmessung, sondern aus der Pumpenleistung
    # abgeleitet - schaltet der Schwimmer der Tauchpumpe zu frueh ab, stand noch
    # Wasser im Fass. 148 l in 2 Minuten waeren 74 l/min Schwerkraft; gemessen
    # sind 13,6 bis 15,4.
    my $h = build();
    Gartenbewaesserung_SetIbcLevel($h, 500, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    # barrelEmpty direkt setzen statt ueber den Sensor: der Sensorweg startet das
    # Nachfuellen selbst, hier soll genau EIN Transfer laufen.
    main::readingsSingleUpdate($h, "barrelEmpty", "yes", 0);
    Gartenbewaesserung_StartIBCtoBarrel($h);
    main::advance(120);                               # 2 min
    sens("barrelFull", "yes");

    is(rd("lastIbcToBarrelEnd"), "barrelFull", "Ende auf dem Kontakt");
    is(rd("ibcToBarrelFlow_lpm"), "12.2", "74 l/min werden nicht gelernt");
    my $g = rd("lastIbcToBarrelVolume_l");
    ok_true($g >= 22 && $g <= 27,
            "gebucht wird Rate x Zeit, also ~24 l statt 148 (ist: $g)");
}

scenario("CC Ein plausibler Transfer leer->voll misst weiterhin (v1.0.82)");
{
    # Gegenprobe zu BB: ohne sie waere die Bremse eine Verschlimmbesserung -
    # dieser Zweig ist die einzige Stelle, die die Schwerkraftrate ueberhaupt
    # kalibriert. 10 Minuten fuer 148 l sind 14,8 l/min, also im Rahmen.
    my $h = build();
    Gartenbewaesserung_SetIbcLevel($h, 500, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    main::readingsSingleUpdate($h, "barrelEmpty", "yes", 0);
    Gartenbewaesserung_StartIBCtoBarrel($h);
    main::advance(600);                               # 10 min
    sens("barrelFull", "yes");

    is(rd("lastIbcToBarrelVolume_l"), 148, "volles Fassmass gebucht");
    is(rd("ibcToBarrelFlow_lpm"), "13.0", "Rate lernt: 0,7 x 12,2 + 0,3 x 14,8");
    is(rd("ibcLevel_l"), 352, "und genau die 148 gehen dem IBC ab");
}

scenario("DD Bei offenem Hahn wird der Schwimmer-Anteil abgezogen (v1.0.82)");
{
    # Solange das Fass unter barrelFloatLevel steht, speist das Schwimmerventil
    # mit; bei 81 l und 12,2 + 4,4 l/min Zulauf sind das die ersten 4,9 Minuten,
    # also rund 22 l. Von den 148 l zwischen den Kontakten kamen damit ~126 aus
    # dem IBC. Ohne den Abzug bucht der Transfer dem IBC Wasser ab, das dort nie
    # wegging.
    my $h = build(mains => "on");
    Gartenbewaesserung_SetIbcLevel($h, 500, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    main::readingsSingleUpdate($h, "barrelEmpty", "yes", 0);
    Gartenbewaesserung_StartIBCtoBarrel($h);
    main::advance(600);
    sens("barrelFull", "yes");

    my $g = rd("lastIbcToBarrelVolume_l");
    ok_true($g >= 124 && $g <= 128,
            "~126 l aus dem IBC statt der vollen 148 (ist: $g)");
}

scenario("EE Ausreisser-Bremse beim Giessen (v1.0.82)");
{
    # LearnWateringFlow war die letzte Lernstelle ohne Plausibilitaetspruefung.
    # 148 l auf 2 Minuten Ventilzeit sind 74 l/min - genau der Wert, der am
    # 22.08. in valve1Flow_lpm stand, weil ein noch offenes Ventil in
    # drawMinutes fehlte. Direkt gesetzt statt ueber einen Giesslauf: die Bremse
    # soll auch dann greifen, wenn die Ursache eine andere ist als 2026-08-22.
    my $h = build();
    sens("barrelFull", "yes");                        # setzt den Lern-Anker
    main::readingsSingleUpdate($h, "valve1Flow_lpm", 14.3, 0);
    $h->{HELPER}{drawTainted} = 0;
    $h->{HELPER}{drawMinutes} = 2;
    $h->{HELPER}{drawByValve} = { 1 => 2 };
    Gartenbewaesserung_LearnWateringFlow($h);
    is(rd("valve1Flow_lpm"), "14.3", "74 l/min wird nicht gelernt");

    # Gegenprobe: 12 Minuten sind 12,3 l/min gegen ein Nennmass von 18,5 - das
    # muss durchgehen, sonst lernt der Kreis nie wieder etwas.
    $h->{HELPER}{drawTainted} = 0;
    $h->{HELPER}{drawMinutes} = 12;
    $h->{HELPER}{drawByValve} = { 1 => 12 };
    Gartenbewaesserung_LearnWateringFlow($h);
    is(rd("valve1Flow_lpm"), "13.7", "ein plausibler Lauf lernt weiterhin");
}

scenario("FF disable nimmt dem Modul nicht dauerhaft den Takt (v1.0.82)");
{
    # CheckSchedule loeschte seinen Timer, BEVOR es bei disable/manualMode
    # ausstieg - neu armiert wird nur in Define und StopAll. Ein einziges
    # "attr bw disable 1" hat den Minutentakt damit fuer immer erledigt, und mit
    # ihm MainsFillTick, MainsMeterTick und MainsFillIbcTick. Ein "disable 0"
    # holte nichts zurueck, und gemeldet wurde es nirgends.
    my $h = build(mains => "on");
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    main::advance(120);
    my $vorher = rd("mainsDirect_total_l");
    ok_true($vorher > 0, "der Zaehler laeuft ueberhaupt (ist: $vorher)");

    $attr{bw}{disable} = 1;
    main::advance(300);
    is(rd("mainsDirect_total_l"), $vorher, "abgeschaltet zaehlt nichts weiter");

    delete $attr{bw}{disable};
    main::advance(600);
    my $nachher = rd("mainsDirect_total_l");
    ok_true($nachher > $vorher,
            "nach dem Einschalten laeuft der Takt wieder (ist: $nachher)");
}

scenario("GG Verregneter Pumpenlauf lernt keine Rate (v1.0.83)");
{
    # Der Fall vom 31.08.: waehrend der sieben Minuten Ernte regnete es weiter
    # (harvest_today_l 100,6 -> 237,9). Die Pumpe bewegte damit mehr als das
    # bekannte Fassmass, und die Rate kam zu NIEDRIG heraus - 35,4 fiel auf 32,5
    # und sah nach einem zusetzenden Filter aus.
    my $h = build(attr => { rainAmountDevice => "sens:regen_mm",
                            roofArea => 45, runoffCoefficient => 0.8 });
    main::readingsSingleUpdate($h, ".rainAccum", 10.0, 0);
    sens("barrelFull", "yes");                        # voll -> Ernte von Hand
    Gartenbewaesserung_StartIBCFill($h, 1);
    # 5 min: lang genug, dass der Durchsatz-Deckel aus v1.0.80 NICHT greift -
    # sonst prueft das Szenario den alten Deckel statt der neuen Regel.
    main::advance(300);
    main::readingsSingleUpdate($h, ".rainAccum", 13.8, 0);   # 3,8 mm = 137 l
    sens("barrelEmpty", "yes");

    is(rd("ibcFillFlow_lpm"), "34.2", "Rate bleibt stehen statt auf 32,8 zu fallen");
    ok_true(rd("lastIbcFillVolume_l") ne "(fehlt)", "gebucht wird der Lauf trotzdem");
}

scenario("HH Ohne Regen lernt derselbe Lauf weiterhin (v1.0.83)");
{
    # Gegenprobe zu GG - ohne sie waere das Veto eine Verschlimmbesserung.
    my $h = build(attr => { rainAmountDevice => "sens:regen_mm",
                            roofArea => 45, runoffCoefficient => 0.8 });
    main::readingsSingleUpdate($h, ".rainAccum", 10.0, 0);
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartIBCFill($h, 1);
    main::advance(300);
    sens("barrelEmpty", "yes");                       # kein Regen dazwischen

    ok_true(rd("ibcFillFlow_lpm") != 34.2,
            "Rate lernt (ist: " . rd("ibcFillFlow_lpm") . ")");
}

scenario("II Kalibrierlauf verweigert bei offenem Hahn (v1.0.83)");
{
    # Bei offenem Hahn speist das Schwimmerventil beide Richtungen mit - das
    # Ergebnis waere ein Modell statt einer Messung.
    my $h = build(mains => "on");
    Gartenbewaesserung_SetIbcLevel($h, 500, "test", 1);
    my $err = Gartenbewaesserung_CalibrateStart($h);
    ok_true(!!(defined($err) && $err =~ /mains tap/), "abgelehnt (: " . ($err // "undef") . ")");
    is(relay("POWER8"), "OFF", "und nichts laeuft an");
    is(rd("calibration"), "(fehlt)", "kein Lauf vermerkt");
}

scenario("JJ Kalibrierlauf misst beide Raten in drei Phasen (v1.0.83)");
{
    my $h = build();
    Gartenbewaesserung_SetIbcLevel($h, 500, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 81, "test", 1);

    ok_true(!defined(Gartenbewaesserung_CalibrateStart($h)), "Lauf startet ohne Fehler");
    main::advance(10);                                # pumpStartDelay abwarten
    is(relay("POWER8"), "ON", "Phase 0: Pumpe laeuft");

    main::advance(160);
    sens("barrelEmpty", "yes");                       # Fass leer
    main::advance(20);                                # Tick schaltet weiter
    is(relay("POWER5"), "ON", "Phase 1: Transferventil offen");
    sens("barrelEmpty", "no");                        # Wasser steigt, Kontakt frei

    main::advance(600);                               # 10 min Schwerkraft
    sens("barrelFull", "yes");
    main::advance(20);                                # Tick startet Phase 2 (sieht fromFull)
    sens("barrelFull", "no");                         # Pegel faellt wieder
    is(relay("POWER8"), "ON", "Phase 2: Pumpe laeuft wieder");

    main::advance(280);
    sens("barrelEmpty", "yes");
    main::advance(20);

    is(rd("calibration"), "idle", "Lauf beendet");
    is(rd("calibrationResult"), "ok", "als geglueckt vermerkt");
    ok_true(rd("calibrationGravityFlow_lpm") ne "(fehlt)",
            "Schwerkraftrate gemessen (ist: " . rd("calibrationGravityFlow_lpm") . ")");
    ok_true(rd("calibrationPumpFlow_lpm") ne "(fehlt)",
            "Pumpenrate gemessen (ist: " . rd("calibrationPumpFlow_lpm") . ")");
    ok_true(!!(rd("calibrationFilter") =~ /%/),
            "Filteraussage dabei (ist: " . rd("calibrationFilter") . ")");
}

scenario("KK Regen waehrend des Kalibrierlaufs bricht ab (v1.0.83)");
{
    my $h = build(attr => { rainAmountDevice => "sens:regen_mm",
                            roofArea => 45, runoffCoefficient => 0.8 });
    main::readingsSingleUpdate($h, ".rainAccum", 10.0, 0);
    Gartenbewaesserung_SetIbcLevel($h, 500, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 81, "test", 1);
    ok_true(!defined(Gartenbewaesserung_CalibrateStart($h)), "Lauf startet ohne Fehler");

    main::advance(30);
    main::readingsSingleUpdate($h, ".rainAccum", 10.5, 0);   # 0,5 mm = 18 l
    main::advance(20);

    ok_true(!!(rd("calibrationResult") =~ /aborted/),
            "Regen bricht ab (: " . rd("calibrationResult") . ")");
    is(relay("POWER8"), "OFF", "Pumpe aus");
    is(rd("calibration"), "idle", "Zustand aufgeraeumt");
}

scenario("LL Vorschau: Bedarf, Vorrat und Deckung (v1.0.84)");
{
    # Raten der Testanlage, nicht die der echten Anlage:
    # 10 x 18,5 + 20 x 14,2 + 11 x 15 = 185 + 284 + 165 = 634 l
    my $h = build();
    Gartenbewaesserung_SetIbcLevel($h, 500, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 100, "test", 1);
    main::advance(70);                                # ein Minutentakt

    is(rd("cycleWaterNeeded_l"), 634, "Bedarf aus Dauer x Rate je Kreis");
    is(rd("cycleWaterAvailable_l"), 600, "Vorrat = IBC + Fass");
    is(rd("cycleCoverage_pct"), 95, "Deckung 600/634 = 95 %");

    # Der gelernte Wert schlaegt das Attribut - dieselbe Reihenfolge wie bei
    # der Buchung, sonst rechnete die Vorschau mit anderen Zahlen als das Modul.
    main::readingsSingleUpdate($h, "valve1Flow_lpm", 30, 0);
    main::advance(70);
    is(rd("cycleWaterNeeded_l"), 749, "gelernte Rate 30 statt Attribut 18,5 (+115 l)");
}

scenario("MM Unterbrochener Lauf verfaellt statt Stunden spaeter anzulaufen (v1.0.84)");
{
    # Der Fall: Hahn zu, IBC leer. Das Modul merkt sich den Rest und wartet auf
    # Wasser - bei zugedrehtem Hahn hebt aber nur Regen die barrelEmpty-Sperre
    # auf. Kommt der zwei Tage spaeter mittags, liefe die Nachtbewaesserung
    # dann an. Nach barrelEmptyResumeMaxAge wird stattdessen verworfen.
    my $h = build(attr => { barrelEmptyResumeMaxAge => 6 });
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartWatering($h);
    main::advance(120);
    is(rd("currentValve"), 1, "Kreis 1 laeuft");

    sens("barrelEmpty", "yes");                       # Wasser ist alle
    ok_true($h->{HELPER}{barrelEmptyResumePending}, "Rest ist gemerkt");

    main::advance(7 * 3600);                          # sieben Stunden spaeter
    sens("barrelEmpty", "no");                        # jetzt kaeme Wasser
    # Seit v1.0.88 laesst die Fass-leer-Pause bei vollem Fass (der Kontakt
    # steht hier noch) gar nicht erst warten, sondern ruft Resume selbst - der
    # Verfall steht dann schon im Reading, ein zweiter Aufruf liefert "none".
    my $st = Gartenbewaesserung_ResumeAfterBarrelEmpty($h);
    ok_true($st eq "expired" || rd("lastCycleAborted") =~ /expired/,
            "Lauf ist verfallen (Resume: $st)");
    main::advance(10);                                # Resume oeffnet erst nach 2 s
    is(relay("POWER1"), "OFF", "und Kreis 1 laeuft NICHT wieder an");
    ok_true(rd("lastCycleAborted") ne "(fehlt)", "als verfallen protokolliert");
}

scenario("NN Innerhalb der Frist wird weiterhin fortgesetzt (v1.0.84)");
{
    # Gegenprobe zu MM - ohne sie waere das Verfallsdatum eine
    # Verschlimmbesserung: der normale Fall ist eine Pause von Minuten.
    my $h = build(attr => { barrelEmptyResumeMaxAge => 6 });
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartWatering($h);
    main::advance(120);
    sens("barrelEmpty", "yes");

    main::advance(600);                               # zehn Minuten
    sens("barrelEmpty", "no");
    my $st = Gartenbewaesserung_ResumeAfterBarrelEmpty($h);

    ok_true($st eq "resumed" || $st eq "none",
            "kein Verfall nach zehn Minuten (ist: $st)");
    ok_true(rd("lastCycleAborted") eq "(fehlt)", "nichts als verfallen vermerkt");
}

scenario("OO Rotation dreht den Startkreis weiter (v1.0.84)");
{
    # Ohne Rotation trifft ein Wassermangel immer dieselben hinteren Kreise.
    my $h = build(attr => { rotateCircuits => 1 });
    sens("barrelFull", "yes");

    my @start;
    for my $runde (1 .. 4) {
        Gartenbewaesserung_StartWatering($h);
        push @start, rd("cycleFirstValve");
        Gartenbewaesserung_StopAll($h);
        main::advance(5);
    }
    is(join(",", @start), "1,2,3,1", "Startkreis wandert 1 -> 2 -> 3 -> 1");
}

scenario("PP Ohne rotateCircuits bleibt die Reihenfolge fest (v1.0.84)");
{
    my $h = build();                                  # Attribut nicht gesetzt
    sens("barrelFull", "yes");

    my @start;
    for my $runde (1 .. 3) {
        Gartenbewaesserung_StartWatering($h);
        push @start, rd("cycleFirstValve");
        Gartenbewaesserung_StopAll($h);
        main::advance(5);
    }
    is(join(",", @start), "1,1,1", "immer Kreis 1, altes Verhalten unveraendert");
}

scenario("QQ Kalibrierlauf SETZT die gelernte Pumpenrate (v1.0.85 / v1.0.92)");
{
    # Der Fall vom 31.08.: gemessen 148 l in 4,8 min = 30,8 l/min, im Reading
    # stand danach 31,6 - die gedaempfte Mischung 0,7 x alt + 0,3 x neu. Ein
    # Kalibrierlauf verschluckte damit 70 % seiner eigenen Neuigkeit, und die
    # Filteraussage haengt daran. Hier auf die Spitze getrieben: das Reading
    # steht auf 50, die Messung liegt bei gut 30.
    #
    # v1.0.85 trennte Messung und gelernten Wert; seit v1.0.92 UEBERNIMMT ein
    # geglueckter Lauf die Messung auch ins Reading. Die Schwerkraft bleibt
    # gedaempft, sie haengt am IBC-Stand - deshalb steht sie hier auf 18 und
    # muss oben bleiben.
    my $h = build();
    main::readingsSingleUpdate($h, "ibcFillFlow_lpm", 50, 0);
    main::readingsSingleUpdate($h, "ibcToBarrelFlow_lpm", 18, 0);
    Gartenbewaesserung_SetIbcLevel($h, 500, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 81, "test", 1);
    Gartenbewaesserung_CalibrateStart($h);

    main::advance(170);
    sens("barrelEmpty", "yes");
    main::advance(20);
    sens("barrelEmpty", "no");
    main::advance(600);
    sens("barrelFull", "yes");
    main::advance(20);
    sens("barrelFull", "no");
    main::advance(280);
    sens("barrelEmpty", "yes");
    main::advance(20);

    my $gemessen = rd("calibrationPumpFlow_lpm");
    ok_true($gemessen >= 28 && $gemessen <= 33,
            "gemeldet wird die Messung ~30, nicht der Mittelwert 44 (ist: $gemessen)");
    is(rd("ibcFillFlow_lpm"), $gemessen,
       "das gelernte Reading uebernimmt die Messung (v1.0.92)");
    ok_true(rd("ibcToBarrelFlow_lpm") > 15,
            "die Schwerkraft bleibt gedaempft, sie haengt am IBC-Stand (ist: "
            . rd("ibcToBarrelFlow_lpm") . ")");

    # 30 von 34,2 sind 88 % - unter der neuen Schwelle 93, ueber der alten 85.
    ok_true(!!(rd("calibrationFilter") =~ /check the filter/),
            "Filter wird angemahnt (ist: " . rd("calibrationFilter") . ")");
    ok_true(rd("calibrationGravityAtIbc_l") ne "(fehlt)",
            "IBC-Stand zur Schwerkraftmessung dabei (ist: "
            . rd("calibrationGravityAtIbc_l") . ")");
}

scenario("KKK Eine unglaubwuerdige Kalibrierung laesst die Rate stehen (v1.0.92)");
{
    # Gegenstueck zu QQ. Liegt die Messung voellig neben dem ATTRIBUT, darf
    # sie die gelernte Rate nicht setzen - sonst reisst ein misslungener Lauf
    # sie um. Erzwungen ueber ein absurd kleines Attribut (5 gegen gemessene
    # ~30), das ist der einzige Eingang, den beide Bremsen teilen.
    #
    # Der Test wird gegen v1.0.91 NICHT rot - dort gibt es die Uebernahme ja
    # gar nicht. Er sichert die Bremse der Uebernahme ab: faellt sie weg,
    # steht hier 30 statt 33.
    my $h = build(attr => { ibcFillFlow_lpm => 5 });
    main::readingsSingleUpdate($h, "ibcFillFlow_lpm", 33, 0);
    Gartenbewaesserung_SetIbcLevel($h, 500, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 81, "test", 1);
    Gartenbewaesserung_CalibrateStart($h);

    main::advance(170);
    sens("barrelEmpty", "yes");
    main::advance(20);
    sens("barrelEmpty", "no");
    main::advance(600);
    sens("barrelFull", "yes");
    main::advance(20);
    sens("barrelFull", "no");
    main::advance(280);
    sens("barrelEmpty", "yes");
    main::advance(20);

    my $gem = rd("calibrationPumpFlow_lpm");
    ok_true($gem > 4 * 5,
            "die Messung liegt weit ueber dem Attribut 5 (ist: $gem)");
    is(rd("ibcFillFlow_lpm"), "33", "die gelernte Rate bleibt unangetastet");
}

scenario("RR Ein sauberer Filter wird nicht angemahnt (v1.0.85)");
{
    # Gegenprobe zu QQ: bei einer Rate auf Nennhoehe darf nichts gemeldet
    # werden, sonst waere die schaerfere Schwelle nur ein Dauerwarner.
    my $h = build();
    Gartenbewaesserung_SetIbcLevel($h, 500, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 81, "test", 1);
    Gartenbewaesserung_CalibrateStart($h);

    main::advance(170);
    sens("barrelEmpty", "yes");
    main::advance(20);
    sens("barrelEmpty", "no");
    main::advance(600);
    sens("barrelFull", "yes");
    main::advance(20);
    sens("barrelFull", "no");
    main::advance(245);                               # ~4,4 min -> rund 34 l/min
    sens("barrelEmpty", "yes");
    main::advance(20);

    ok_true(!!(rd("calibrationFilter") =~ /- ok$/),
            "kein Fehlalarm (ist: " . rd("calibrationFilter") . ")");
}

scenario("SS Regen waehrend der Ernte wird mitgebucht (v1.0.86)");
{
    # Der Lauf vom 31.08. 14:14-14:21: volles Fass, 7 Minuten Pumpe, und es
    # regnete durch. Gebucht wurden 148 (Fassmass), obwohl die Pumpe in der Zeit
    # rund 217 l bewegt hat - das Regenwasser lief waehrend des Pumpens nach.
    # Die Differenz fehlte dem IBC und summierte sich ueber Tage auf.
    my $h = build(attr => { rainAmountDevice => "sens:regen_mm",
                            roofArea => 45, runoffCoefficient => 0.8 });
    main::readingsSingleUpdate($h, ".rainAccum", 10.0, 0);
    Gartenbewaesserung_SetIbcLevel($h, 100, "test", 1);
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartIBCFill($h, 1);
    main::advance(420);                               # 7 min
    main::readingsSingleUpdate($h, ".rainAccum", 13.8, 0);   # 3,8 mm = 137 l
    sens("barrelEmpty", "yes");

    # 34,2 l/min x 7 min = 239 l Pumpenkapazitaet; 148 + 137 = 285 waeren zu
    # viel, gedeckelt wird auf die Kapazitaet.
    my $g = rd("lastIbcFillVolume_l");
    ok_true($g > 148, "mehr als das blosse Fassmass gebucht (ist: $g)");
    ok_true($g <= 240, "aber nie mehr als die Pumpe schafft (ist: $g)");
    is(rd("ibcFillFlow_lpm"), "34.2", "gelernt wird aus dem Lauf weiterhin nichts");
}

scenario("TT Ohne Regen bleibt die Buchung auf dem Fassmass (v1.0.86)");
{
    # Gegenprobe zu SS: ohne Regen darf sich an der Buchung nichts aendern,
    # sonst schreibt der Fix dem IBC Wasser gut, das es nicht gab.
    my $h = build(attr => { rainAmountDevice => "sens:regen_mm",
                            roofArea => 45, runoffCoefficient => 0.8 });
    main::readingsSingleUpdate($h, ".rainAccum", 10.0, 0);
    Gartenbewaesserung_SetIbcLevel($h, 100, "test", 1);
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartIBCFill($h, 1);
    main::advance(300);
    sens("barrelEmpty", "yes");                       # kein Regen dazwischen

    is(rd("lastIbcFillVolume_l"), 148, "genau das Fassmass, kein Zuschlag");
}

scenario("UU Transfer ohne barrelFull nach voller erlaubter Zeit meldet IBC leer (v1.0.87)");
{
    # barrelFillTimeout 0: die alte Uhr ist AUS. Kommt der Alarm trotzdem, dann
    # aus dem Transferende - genau da soll er herkommen. Auf v1.0.86 bleibt er
    # ohne die Uhr stumm.
    my $h = build(attr => { barrelFillTimeout => 0, ibcToBarrelDuration => 14 });
    Gartenbewaesserung_SetIbcLevel($h, 30, "test", 1);   # IBC praktisch leer
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    is(rd("barrelFillTimeoutAlert"), "no", "vorher kein Alarm");

    Gartenbewaesserung_StartIBCtoBarrel($h);
    main::advance(14 * 60 + 40);                      # Deckel erreicht, kein Kontakt

    is(relay("POWER5"), "OFF", "Deckel hat zugemacht");
    is(rd("barrelFillTimeoutAlert"), "yes", "Alarm aus dem Transferende, ohne eigene Uhr");
}

scenario("VV Kein Alarm bei Kontakt oder vorzeitigem Stopp (v1.0.87)");
{
    # Gegenprobe: ein Transfer, der den Kontakt erreicht, und einer, der vor
    # Ablauf der erlaubten Zeit von Hand endet, sind beide kein Befund.
    my $h = build(attr => { barrelFillTimeout => 0, ibcToBarrelDuration => 14 });
    Gartenbewaesserung_SetIbcLevel($h, 500, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);

    Gartenbewaesserung_StartIBCtoBarrel($h);
    main::advance(600);
    sens("barrelFull", "yes");
    is(rd("barrelFillTimeoutAlert"), "no", "Kontakt kam nach 10 min: kein Alarm");

    sens("barrelFull", "no");
    Gartenbewaesserung_StartIBCtoBarrel($h);
    main::advance(120);
    Gartenbewaesserung_StopIBCtoBarrel($h, "manual");
    is(rd("barrelFillTimeoutAlert"), "no", "nach 2 min von Hand gestoppt: kein Befund");
}

scenario("WW validate prueft Physik < Deckel < Alarm (v1.0.87)");
{
    # Die Konfiguration vom 29.08.: Timeout 12 unter einem Deckel von 14.
    my $h = build(attr => { barrelFillTimeout => 12, ibcToBarrelDuration => 14 });
    my $r = Gartenbewaesserung_ValidateConfig($h);
    ok_true(!!($r =~ /barrelFillTimeout \(12 min\) is not above ibcToBarrelDuration/),
            "Timeout unter dem Deckel wird angemahnt");

    # Ohne Timeout: dazu keine Zeile. Der Deckel 14 gegen 148/12,2 = 12,1 min
    # ist knapp und wird zu Recht angemahnt - das ist eine andere Meldung.
    my $h2 = build(attr => { barrelFillTimeout => 0, ibcToBarrelDuration => 14 });
    my $r2 = Gartenbewaesserung_ValidateConfig($h2);
    ok_true(!!($r2 !~ /barrelFillTimeout/), "ohne Timeout keine Meldung dazu");
    ok_true(!!($r2 =~ /ibcToBarrelDuration \(14 min\) leaves little room/),
            "Deckel zu knapp ueber der Physik wird angemahnt");

    # Deckel 20 gegen 12,1 min Bedarf: in Ordnung, keine Warnung dazu.
    my $h3 = build(attr => { barrelFillTimeout => 0, ibcToBarrelDuration => 20 });
    my $r3 = Gartenbewaesserung_ValidateConfig($h3);
    ok_true(!!($r3 !~ /leaves little room/), "Deckel 20 ist nicht knapp");
}

# --- Der schnelle Hahn (Peki-Ventil 22,5 l/min, 03.09.2026) -------------------
my %PEKI = (barrelUsableVolume => 161, barrelFloatLevel => 87,
            mainsFillFlow_lpm => 22.5, ibcFillFlow_lpm => 37.4,
            valve1Flow_lpm => 15.6, valve2Flow_lpm => 27.6, valve3Flow_lpm => 8.2);

scenario("XX Ernte mit offenem schnellem Hahn: Zulauf nur unter Schwimmerhoehe, nichts gelernt (v1.0.88)");
{
    # Der Lauf vom 03.09. 20:16-20:23: volles Fass (161), Hahn auf mit 22,5,
    # Pumpe 7,6 min bis leer. Alt: Zulauf ueber die ganze Zeit (171 l) -> 332 l
    # "bekannte Menge" und 43,7 l/min in die gelernte Rate. Neu: das Ventil ist
    # erst unter 87 l offen, also rund 5,6 der 7,6 Minuten -> ~287 l, und die
    # Rate bleibt, wie sie war.
    my $h = build(mains => "on", attr => { %PEKI });
    main::readingsSingleUpdate($h, "ibcFillFlow_lpm", 37.4, 0);
    Gartenbewaesserung_SetIbcLevel($h, 300, "test", 1);
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartIBCFill($h, 1);
    main::advance(456);                               # 7,6 min
    sens("barrelEmpty", "yes");

    my $g = rd("lastIbcFillVolume_l");
    ok_true($g >= 270 && $g <= 300, "gebucht ~287 l, nicht 332 (ist: $g)");
    is(rd("ibcFillFlow_lpm"), "37.4", "Pumpenrate aus einem Lauf mit offenem Hahn nicht gelernt");
    my $n = grep { /no pump rate learned from it/ } @main::LOG;
    ok_true($n == 1, "und das steht so im Log");
}

scenario("YY Fass-leer-Pause aus der Leitung endet auf Schwimmerhoehe (v1.0.88)");
{
    # IBC leer, kein Fuellventil (wie in der Anlage): die Pause fuellt ueber das
    # Schwimmerventil. 87 l bei 22,5 l/min sind knapp vier Minuten - alt wartete
    # die Pause trotzdem die vollen 20 ab.
    my $h = build(mains => "on", attr => { %PEKI, wateringPauseDuration => 20,
                                           wateringPauseInterval => 0 });
    sens("ibcEmpty", "yes");
    Gartenbewaesserung_SetBarrelLevel($h, 161, "test", 1);
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartWatering($h);
    main::advance(120);
    is(relay("POWER1"), "ON", "Kreis 1 laeuft");
    sens("barrelFull", "no");
    sens("barrelEmpty", "yes");                       # Pumpe meldet leer
    main::advance(5);
    is(relay("POWER1"), "OFF", "Kreis 1 gestoppt");
    sens("barrelEmpty", "no");                        # Schwimmerventil hat nachgefuellt
    ok_true(!!$h->{HELPER}{barrelEmptyRefillPause}, "Nachfuellpause laeuft");
    is($h->{HELPER}{barrelEmptyRefillPauseSource}, "water_supply", "Quelle ist die Leitung");

    main::advance(8 * 60);                            # 87/22,5 = 3,9 min + Anker-Minute
    ok_true(!$h->{HELPER}{barrelEmptyRefillPause}, "Pause nach 8 min vorbei, nicht erst nach 20");
    my $l = rd("barrelLevel_l");
    ok_true($l >= 85 && $l <= 87, "Fass steht auf Schwimmerhoehe (ist: $l)");
    is(relay("POWER1"), "ON", "Kreis 1 laeuft weiter");
}

scenario("DDD Giess-Pause aus der Leitung endet ebenfalls auf Schwimmerhoehe (v1.0.88)");
{
    # Dieselbe Regel fuer die Pause nach wateringPauseInterval: IBC leer, Hahn
    # auf, Fass nach vier Minuten auf Hoehe - weiter statt 20 Minuten warten.
    my $h = build(mains => "on", attr => { %PEKI, wateringPauseInterval => 4,
                                           wateringPauseDuration => 20 });
    sens("ibcEmpty", "yes");
    Gartenbewaesserung_SetBarrelLevel($h, 161, "test", 1);
    Gartenbewaesserung_StartWatering($h);
    main::advance(4 * 60 + 10);
    ok_true(!!$h->{HELPER}{pauseActive}, "Giess-Pause laeuft");
    is($h->{HELPER}{pauseSource}, "water_supply", "Quelle ist die Leitung");
    is(relay("POWER1"), "OFF", "Ventil zu");
    # Fass steht nach 4,2 min Kreis 1 bei 161 - 65 = 96, also schon UEBER der
    # Schwimmerhoehe: die Pause hat nichts nachzufuellen und endet beim
    # naechsten Takt.
    main::advance(2 * 60);
    ok_true(!$h->{HELPER}{pauseActive}, "Pause nach 2 min vorbei statt nach 20");
    is(relay("POWER1"), "ON", "Kreis 1 laeuft weiter");
}

scenario("ZZ Zulauf waehrend eines Kreises wird gezaehlt und von der Entnahme abgezogen (v1.0.88)");
{
    # Kreis 1 (15,6 l/min) aus vollem Fass, Hahn 22,5: nach (161-87)/15,6 = 4,7
    # Minuten steht das Fass auf Schwimmerhoehe, danach liefert der Hahn genau
    # die Entnahme. 10 Minuten Kreis -> 5,3 min x 15,6 = 82 l Leitungswasser,
    # das Fass endet bei 87 statt bei 5. Alt: Zaehler 0, Fass 5.
    my $h = build(mains => "on", attr => { %PEKI });
    Gartenbewaesserung_SetBarrelLevel($h, 161, "test", 1);
    sens("barrelFull", "yes");
    main::readingsSingleUpdate($h, "mainsDirect_total_l", 0, 0);
    main::readingsSingleUpdate($h, ".mainsDirectSeconds", 0, 0);
    Gartenbewaesserung_StartWatering($h);
    main::advance(10 * 60 + 5);                       # Kreis 1 hat 10 min

    my $z = rd("mainsDirect_total_l");
    ok_true($z >= 70 && $z <= 90, "Zaehler ~82 l aus dem laufenden Kreis (ist: $z)");
    my $l = rd("barrelLevel_l");
    ok_true($l >= 84 && $l <= 90, "Fass endet auf Schwimmerhoehe, nicht bei 5 (ist: $l)");
    ok_true(!!$h->{HELPER}{drawTainted}, "aus so einem Lauf wird keine Giessrate gelernt");
}

scenario("AAA Zulauf, der schneller ist als der Kreis, zaehlt nur die Entnahme; Hahn zu zaehlt nichts (v1.0.88)");
{
    # Gegenprobe zu ZZ: Kreis 2 zieht 27,6 > 22,5 - der Hahn laeuft voll, das
    # Fass sinkt netto um 5 l/min. Und bei zugedrehtem Hahn darf sich nichts
    # aendern, sonst erfindet der Fix Wasser.
    my $h = build(mains => "on", attr => { %PEKI, activeValves => "2" });
    Gartenbewaesserung_SetBarrelLevel($h, 161, "test", 1);
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartWatering($h);
    main::advance(10 * 60 + 5);                       # 10 von 20 min Kreis 2
    # (161-87)/27,6 = 2,7 min bis Schwimmer, dann 7,3 min x 22,5 = 165 l
    my $z = rd("mainsDirect_total_l");
    ok_true($z >= 150 && $z <= 180, "Hahn voll offen: ~165 l in 7,3 min (ist: $z)");

    my $h2 = build(mains => "off", attr => { %PEKI });
    Gartenbewaesserung_SetBarrelLevel($h2, 161, "test", 1);
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartWatering($h2);
    main::advance(10 * 60 + 5);
    is(rd("mainsDirect_total_l"), "(fehlt)", "Hahn zu: kein Zaehlerstand entsteht");
    my $l = rd("barrelLevel_l");
    ok_true($l >= 3 && $l <= 7, "Hahn zu: Kreis 1 zieht das Fass auf 5 l (ist: $l)");
}

scenario("BBB Aendern von mainsFillFlow_lpm friert den Zaehlerstand ein (v1.0.88)");
{
    # 03.09.: 4,4 -> 22,5 verfuenffachte die Historie (5400 -> 27722 l). Die
    # bisherigen Sekunden gehoeren zur alten Rate.
    my $h = build(mains => "on");                     # 4,4 l/min
    $h->{HELPER}{watering} = 1;                       # MainsFillTick setzt aus (wie V)
    main::readingsSingleUpdate($h, ".mainsDirectSeconds", 3600, 0);
    main::readingsSingleUpdate($h, "mainsDirect_total_l", 264, 0);
    Gartenbewaesserung_SetBarrelLevel($h, 81, "test", 1);   # Ventil zu, nichts laeuft

    my $err = Gartenbewaesserung_Attr("set", "bw", "mainsFillFlow_lpm", 22.5);
    $main::attr{bw}{mainsFillFlow_lpm} = 22.5;        # so setzt es fhem.pl nach AttrFn
    ok_true(!defined($err), "Attribut wird angenommen");
    main::advance(120);
    is(rd("mainsDirect_total_l"), 264, "Stand bleibt 264, wird nicht 1350");

    # Ab jetzt zaehlt die neue Rate: Fass leer, 10 Minuten offen = 225 l dazu.
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    main::advance(60);                                # Anker
    main::advance(10 * 60);
    my $z = rd("mainsDirect_total_l");
    ok_true($z >= 485 && $z <= 492, "264 + 10 min x 22,5 = 489 (ist: $z)");

    Gartenbewaesserung_SetBarrelLevel($h, 81, "test", 1);  # Ventil zu
    Gartenbewaesserung_Set($h, "bw", "resetHarvestStats");
    main::advance(120);
    is(rd("mainsDirect_total_l"), 0, "Reset nimmt die eingefrorenen Liter mit");
}

scenario("EEE Fass-leer-Pause oeffnet das IBC-Ventil nicht in ein volles Fass (v1.0.88)");
{
    # 03.09. 21:21:21: barrelFull und barrelEmpty=no in derselben Sekunde. Die
    # Pause fragte nicht nach dem Kontakt und oeffnete POWER5 - 14 Minuten in
    # ein volles Fass, rund 190 l ins Fallrohr.
    my $h = build(mains => "on", attr => { %PEKI, wateringPauseInterval => 0 });
    Gartenbewaesserung_SetIbcLevel($h, 500, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 161, "test", 1);
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartWatering($h);
    main::advance(60);
    sens("barrelEmpty", "yes");                       # Schwimmerschalter luegt
    main::advance(5);
    is(relay("POWER5"), "OFF", "vor der Freigabe: Ventil zu");
    sens("barrelEmpty", "no");                        # Fass ist aber VOLL
    main::advance(5);
    is(relay("POWER5"), "OFF", "kein IBC-Transfer in ein volles Fass");
    ok_true(!$h->{HELPER}{barrelEmptyRefillPause}, "keine Nachfuellpause");
    is(relay("POWER1"), "ON", "Kreis 1 laeuft sofort weiter");
}

scenario("FFF barrelFull als ZUSTAND schliesst das Ventil auch in der Fass-leer-Pause (v1.0.88)");
{
    # Der Weg vom 03.09. 21:21: Nachfuellen aus dem IBC laeuft, barrelFull
    # kommt, barrelEmpty steht noch -> "Resume blocked". Dann barrelEmpty=no ->
    # Fass-leer-PAUSE (nicht das Nachfuellen) oeffnet POWER5. Kommt barrelFull
    # jetzt nur als ZUSTAND (keine Flanke - das Reading stand ja schon), fand
    # der Waechter zu CheckBarrelFull, und dort kannte kein Zweig diese Pause.
    my $h = build(mains => "off", attr => { %PEKI, wateringPauseInterval => 0 });
    Gartenbewaesserung_SetIbcLevel($h, 500, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 161, "test", 1);
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartWatering($h);
    main::advance(60);
    sens("barrelFull", "no");
    sens("barrelEmpty", "yes");                       # Nachfuellen aus dem IBC
    main::advance(5);
    is(relay("POWER5"), "ON", "automatisches Nachfuellen laeuft");
    sens("barrelFull", "yes");                        # Flanke: Nachfuellen stoppt
    main::advance(2);
    is(relay("POWER5"), "OFF", "Flanke hat zugemacht");
    ok_true(!!$h->{HELPER}{barrelEmptyResumePending}, "Resume steht noch aus (barrelEmpty aktiv)");
    sens("barrelFull", "no");                         # Kontakt flackert kurz weg ...
    sens("barrelEmpty", "no");                        # ... Pause startet aus dem IBC
    main::advance(5);
    ok_true(!!$h->{HELPER}{barrelEmptyRefillPause}, "Fass-leer-Pause laeuft");
    is(relay("POWER5"), "ON", "Ventil offen");
    setr("sens", "barrelFull", "yes");                # nur ZUSTAND, keine Flanke
    main::readingsSingleUpdate($h, "barrelFull", "yes", 0);
    main::advance(45);                                # Waechter tickt alle 30 s
    is(relay("POWER5"), "OFF", "Waechter hat das Ventil zugemacht");
    ok_true(!$h->{HELPER}{barrelEmptyRefillPause}, "Pause beendet");
    is(relay("POWER1"), "ON", "Kreis 1 laeuft weiter");
}

scenario("GGG watered_today_l zaehlt Ventilzeit x Rate, brutto, und faellt beim Tageswechsel (v1.0.89)");
{
    # Kreis 1, 10 min bei 15,6 l/min, Hahn offen: netto verlaesst das Fass
    # weniger (der Hahn schiebt nach), gegossen wurden trotzdem 156 l.
    my $h = build(mains => "on", attr => { %PEKI, wateringPauseInterval => 0 });
    is(rd("watered_today_l"), "(fehlt)", "vorher nichts");
    Gartenbewaesserung_SetBarrelLevel($h, 161, "test", 1);
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartWatering($h);
    main::advance(10 * 60 + 5);
    my $w = rd("watered_today_l");
    ok_true($w >= 150 && $w <= 160, "Kreis 1: ~156 l gegossen, brutto (ist: $w)");

    # Kreis 2 laeuft weiter (27,6 l/min); mitten drin faellt das Fass leer -
    # die bis dahin offene Ventilzeit zaehlt ebenfalls.
    main::advance(4 * 60);
    sens("barrelEmpty", "yes");
    main::advance(5);
    my $w2 = rd("watered_today_l");
    ok_true($w2 >= $w + 100, "abgebrochener Kreis zaehlt bis zum Abbruch mit (ist: $w2)");
    is(rd("watered_total_l"), $w2, "Gesamtzaehler laeuft mit");

    # Tageswechsel: der Minutentakt setzt den Tageswert auf 0, ohne Giessen.
    Gartenbewaesserung_StopAll($h);
    main::advance(25 * 3600);
    is(rd("watered_today_l"), 0, "am naechsten Tag steht 0");
    is(rd("watered_total_l"), $w2, "Gesamt bleibt");
}

scenario("HHH Ernte bei offenem Hahn stoppt auf Schwimmerhoehe (v1.0.90)");
{
    # Volles Fass (161), Hahn auf, automatische Ernte: nur 74 l ueber der
    # Schwimmerhoehe sind Regen. Bei 37,4 l/min sind das 2,0 min - danach muss
    # die Pumpe aus sein, sonst hebt sie ab da Leitungswasser in den IBC.
    my $h = build(mains => "on", attr => { %PEKI });
    main::readingsSingleUpdate($h, "ibcFillFlow_lpm", 37.4, 0);
    Gartenbewaesserung_SetIbcLevel($h, 300, "test", 1);
    Gartenbewaesserung_SetBarrelLevel($h, 161, "test", 1);
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartIBCFill($h, 0);              # 0 = automatisch (Regen)
    main::advance(90);
    is(relay("POWER8"), "ON", "nach 1,5 min pumpt sie noch");
    main::advance(60);
    is(relay("POWER8"), "OFF", "nach 2,5 min ist sie aus - auf Schwimmerhoehe");
    is(rd("lastIbcFillEnd"), "floatLevel", "Endgrund floatLevel");
    my $b = rd("barrelLevel_l");
    ok_true($b >= 82 && $b <= 92, "Fass steht auf Schwimmerhoehe (ist: $b)");
    my $i = rd("ibcLevel_l");
    ok_true($i >= 365 && $i <= 380, "IBC hat die ~74 l Regen bekommen (ist: $i)");
    my $m = rd("mains_total_l");
    ok_true($m eq "(fehlt)" || $m == 0, "kein Leitungswasser im IBC gebucht (ist: $m)");
}

scenario("III Ohne Hahn oder von Hand laeuft die Ernte weiter bis leer (v1.0.90)");
{
    # Gegenproben: Hahn zu -> voll bis leer wie immer; von Hand gestartet ->
    # der Nutzer will das Fass leeren, auch bei offenem Hahn.
    my $h = build(mains => "off", attr => { %PEKI });
    main::readingsSingleUpdate($h, "ibcFillFlow_lpm", 37.4, 0);
    Gartenbewaesserung_SetBarrelLevel($h, 161, "test", 1);
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartIBCFill($h, 0);
    main::advance(180);
    is(relay("POWER8"), "ON", "Hahn zu: nach 3 min laeuft sie noch");
    my $n = grep { /harvesting only/ } @main::LOG;
    is($n, 0, "und kein Abschoepfen im Log");

    my $h2 = build(mains => "on", attr => { %PEKI });
    main::readingsSingleUpdate($h2, "ibcFillFlow_lpm", 37.4, 0);
    Gartenbewaesserung_SetBarrelLevel($h2, 161, "test", 1);
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartIBCFill($h2, 1);             # 1 = von Hand
    main::advance(180);
    is(relay("POWER8"), "ON", "von Hand: nach 3 min laeuft sie noch");

    my $h3 = build(mains => "on", attr => { %PEKI, harvestToFloatLevel => 0 });
    main::readingsSingleUpdate($h3, "ibcFillFlow_lpm", 37.4, 0);
    Gartenbewaesserung_SetBarrelLevel($h3, 161, "test", 1);
    sens("barrelFull", "yes");
    Gartenbewaesserung_StartIBCFill($h3, 0);
    main::advance(180);
    is(relay("POWER8"), "ON", "Attribut 0: nach 3 min laeuft sie noch");
}

scenario("CCC validate ordnet einen schnellen Hahn ein (v1.0.88)");
{
    my $h = build(attr => { %PEKI });
    my $r = Gartenbewaesserung_ValidateConfig($h);
    ok_true(!!($r =~ /mains tap 22.5 l\/min is 60% of the pump rate/), "60 % werden gemeldet");

    my $h2 = build(attr => { %PEKI, mainsFillFlow_lpm => 40 });
    my $r2 = Gartenbewaesserung_ValidateConfig($h2);
    ok_true(!!($r2 =~ /is not below ibcFillFlow_lpm/), "Hahn schneller als Pumpe wird angemahnt");

    my $h3 = build();                                 # 4,4 gegen 34,2 = 13 %
    my $r3 = Gartenbewaesserung_ValidateConfig($h3);
    ok_true(!!($r3 !~ /mains tap/), "langsamer Hahn: keine Meldung");
}

scenario("JJJ Zaehler laeuft waehrend eines Pumpenlaufs mit (v1.0.91)");
{
    # Der Lauf vom 10.09. 20:48-20:59: Fass auf Schwimmerhoehe, Hahn auf,
    # Pumpe hebt in den IBC. Die Schaetzung bleibt die ganze Zeit auf 93,5,
    # weil erst am Laufende gebucht wird - MainsMeterTick fiel deshalb in den
    # Zweig "Stand auf Hoehe = Ventil zu" und schwieg, waehrend der Hahn
    # 22,5 l/min nachlieferte. Real 232 l, gezaehlt 30.
    my $h = build(mains => "on", attr => { %PEKI, barrelFloatLevel => 93.5 });
    Gartenbewaesserung_SetBarrelLevel($h, 93.5, "test", 1);
    main::advance(70);                      # Anker setzen lassen, Stand = Hoehe
    my $vorher = rd("mainsDirect_total_l");
    $vorher = 0 if($vorher !~ /^\d+(?:\.\d+)?$/);

    Gartenbewaesserung_StartIBCFill($h, 1);
    main::advance(10);                      # pumpStartDelay: erst Ventil, dann Pumpe
    is(relay("POWER8"), "ON", "JJJ Pumpe laeuft");
    main::advance(10 * 60);                 # zehn Minuten Pumpenlauf
    my $nachher = rd("mainsDirect_total_l");
    $nachher = 0 if($nachher !~ /^\d+(?:\.\d+)?$/);
    my $delta = $nachher - $vorher;

    # 22,5 l/min x 10 min = 225 l. Der erste Takt setzt nur den Anker, also
    # grosszuegig pruefen - entscheidend ist, dass ueberhaupt gezaehlt wird.
    ok_true($delta > 180 && $delta < 240,
            sprintf("JJJ Zulauf waehrend des Pumpenlaufs gebucht (%.0f l)", $delta));

    # Gegenprobe: bei zugedrehtem Hahn darf nichts dazukommen.
    my $h2 = build(mains => "off", attr => { %PEKI, barrelFloatLevel => 93.5 });
    Gartenbewaesserung_SetBarrelLevel($h2, 93.5, "test", 1);
    main::advance(70);
    my $vor2 = rd("mainsDirect_total_l");
    $vor2 = 0 if($vor2 !~ /^\d+(?:\.\d+)?$/);
    Gartenbewaesserung_StartIBCFill($h2, 1);
    main::advance(10 * 60);
    my $nach2 = rd("mainsDirect_total_l");
    $nach2 = 0 if($nach2 !~ /^\d+(?:\.\d+)?$/);
    is($nach2 - $vor2, 0, "JJJ Hahn zu: der Zaehler bleibt stehen");
}

scenario("LLL Eine Entnahme wird nicht groesser gebucht, als die Quelle hergab (v1.0.93)");
{
    # 13.09.2026 nachgestellt: Fass nach einer Regennacht bei 51 l, IBC leer,
    # Hahn zu. Ventil 2 lief 4,2 min, dann meldete die Pumpe "Fass leer".
    # Gebucht wurden 4,2 x 27,6 = 117 l - aus einem Fass mit 51.
    my $h = build(mains => "off",
                  attr => { valve2Flow_lpm => 27.6, wateringPauseInterval => 0 });
    Gartenbewaesserung_SetBarrelLevel($h, 51, "test", 1);
    Gartenbewaesserung_StartCircuit($h, 2);
    main::advance(10);
    is(rd("currentValve"), 2, "LLL Kreis 2 laeuft");
    main::advance(4 * 60 + 12);
    sens("barrelEmpty", "yes");

    my $gebucht = rd("watered_today_l");
    $gebucht = 0 if($gebucht !~ /^-?\d+(?:\.\d+)?$/);
    # 51 l waren da, mehr kann nicht geflossen sein. Ohne Deckel stehen hier
    # 117 - das ist die Zusicherung, die gegen v1.0.92 rot wird.
    ok_true($gebucht > 0 && $gebucht <= 55,
            "LLL hoechstens der Fassinhalt wird gebucht (ist: $gebucht l, ohne Deckel 117)");
    ok_true(!!(grep { /booking 51 l instead/ } @main::LOG),
            "LLL die Kappung steht im Log");

    # Gegenprobe: ein Lauf, den das Fass traegt, wird NICHT angefasst.
    my $h2 = build(mains => "off",
                   attr => { valve2Flow_lpm => 27.6, wateringPauseInterval => 0 });
    Gartenbewaesserung_SetBarrelLevel($h2, 148, "test", 1);
    Gartenbewaesserung_StartCircuit($h2, 2);
    main::advance(10);
    main::advance(4 * 60 + 12);
    sens("barrelEmpty", "yes");
    my $voll = rd("watered_today_l");
    $voll = 0 if($voll !~ /^-?\d+(?:\.\d+)?$/);
    ok_true($voll > 110 && $voll < 125,
            "LLL volles Fass: die volle Ventilzeit bleibt gebucht (ist: $voll l)");

    # Und der gekappte Lauf darf keine Rate mehr lernen - sonst lernte
    # LearnWateringFlow genau die Rate, an der die Buchung gescheitert ist.
    is(rd("valve2Flow_lpm"), "(fehlt)", "LLL aus dem gekappten Lauf wird nichts gelernt");
}

scenario("MMM lastWaterFlow steht auch dann, wenn der Lauf abbricht (v1.0.93)");
{
    # lastWatering/lastCircuitWatering entstehen nur in FinishWatering bzw.
    # FinishCircuit. Am 13.09. brach jeder Lauf am leeren Fass ab: das
    # Dashboard zeigte "397 l heute gegossen" neben "zuletzt gegossen vor 40
    # Stunden", weil es keinen Zeitstempel fuer "es floss Wasser" gab.
    my $h = build(mains => "off", attr => { wateringPauseInterval => 0 });
    Gartenbewaesserung_SetBarrelLevel($h, 148, "test", 1);
    Gartenbewaesserung_StartWatering($h);
    main::advance(5 * 60);
    sens("barrelEmpty", "yes");

    ok_true(rd("watered_today_l") > 0, "MMM es ist Wasser geflossen");
    is(rd("lastWatering"), "(fehlt)", "MMM kein regulaerer Abschluss, also kein lastWatering");
    ok_true(rd("lastWaterFlow") ne "(fehlt)",
            "MMM lastWaterFlow haelt trotzdem fest, dass gegossen wurde");

    # Gegenprobe: laeuft ein Einzelkreis regulaer durch, stehen beide.
    my $h2 = build(mains => "off", attr => { wateringPauseInterval => 0 });
    Gartenbewaesserung_SetBarrelLevel($h2, 148, "test", 1);
    Gartenbewaesserung_StartCircuit($h2, 3);
    main::advance(11 * 60 + 30);
    is(rd("currentValve"), "none", "MMM Kreis 3 regulaer fertig");
    ok_true(rd("lastCircuitWatering") ne "(fehlt)", "MMM lastCircuitWatering gesetzt");
    ok_true(rd("lastWaterFlow") ne "(fehlt)", "MMM lastWaterFlow ebenso");
}

scenario("NNN manualMode haelt den Zeitplan an, nicht die Buchhaltung (v1.0.94)");
{
    # CheckSchedule ist der einzige Minutentakt. manualMode stand bis v1.0.93 in
    # derselben Bedingung wie disable, also VOR den Ticks - wer die Nachtzyklen
    # abstellen wollte, hielt damit auch den Zaehler an.
    my $h = build(mains => "on", attr => { %PEKI, manualMode => 1 });
    Gartenbewaesserung_SetBarrelLevel($h, 0, "test", 1);
    main::advance(70);
    my $vorher = rd("mainsDirect_total_l");
    $vorher = 0 if($vorher !~ /^\d+(?:\.\d+)?$/);
    main::advance(3 * 60);
    my $nachher = rd("mainsDirect_total_l");
    $nachher = 0 if($nachher !~ /^\d+(?:\.\d+)?$/);
    ok_true($nachher - $vorher > 0,
            sprintf("NNN der Zaehler laeuft trotz manualMode (%.0f l)", $nachher - $vorher));

    # Und der Fuellstand steigt mit - MainsFillTick haengt am selben Takt.
    ok_true(rd("barrelLevel_l") > 0,
            "NNN der Fuellstand steigt bei offenem Hahn mit (ist: " . rd("barrelLevel_l") . ")");

    # Gegenprobe 1: disable bleibt, was es war - gar nichts tun.
    my $h2 = build(mains => "on", attr => { %PEKI, disable => 1 });
    Gartenbewaesserung_SetBarrelLevel($h2, 0, "test", 1);
    main::advance(4 * 60);
    my $aus = rd("mainsDirect_total_l");
    ok_true($aus eq "(fehlt)" || $aus == 0, "NNN disable zaehlt weiterhin nicht (ist: $aus)");

    # Gegenprobe 2: der Zeitplan bleibt bei manualMode wirklich aus. startTime
    # gegen die Wanduhr zu pruefen waere mit der virtuellen Uhr unsauber -
    # gemessen wird deshalb direkt, dass CheckSchedule nicht startet.
    my $h3 = build(attr => { manualMode => 1 });
    Gartenbewaesserung_SetBarrelLevel($h3, 148, "test", 1);
    my ($s, $m, $hh) = localtime(int($main::NOW));
    $attr{bw}{startTime1} = sprintf("%02d:%02d", $hh, $m);
    Gartenbewaesserung_CheckSchedule($defs{bw});
    is(rd("currentValve"), "none", "NNN manualMode: der Zeitplan startet nicht");

    delete $attr{bw}{manualMode};
    Gartenbewaesserung_CheckSchedule($defs{bw});
    is(rd("currentValve"), 1, "NNN ohne manualMode startet derselbe Zeitpunkt sehr wohl");
}

scenario("OOO Die Verfallsfrist zaehlt ab dem ersten Abbruch (v1.0.95)");
{
    # Der Zyklus vom 12.09.2026 nachgestellt: alle zwei Stunden ein kurzer
    # Anlauf, dazwischen leeres Fass. Bis v1.0.94 stellte jeder Abbruch
    # createdAt neu, damit erreichte der Lauf die 6-Stunden-Frist nie.
    my $h = build(mains => "off", attr => { wateringPauseInterval => 0,
                                            barrelEmptyResumeMaxAge => 6,
                                            barrelEmptyMaxRefillAttempts => 0 });
    Gartenbewaesserung_SetBarrelLevel($h, 148, "test", 1);
    Gartenbewaesserung_StartWatering($h);
    main::advance(60);
    sens("barrelEmpty", "yes");                       # erster Abbruch, Uhr laeuft

    # Ein Anlauf: zwei Stunden warten, Wasser da, fortsetzen - und gleich wieder
    # leerlaufen, damit ein NEUER Abbruch entsteht. Genau so hangelt sich der
    # Lauf im Betrieb von Schauer zu Schauer.
    my $wieder = sub {
        main::advance(2 * 3600);
        Gartenbewaesserung_SetBarrelLevel($defs{bw}, 148, "test", 1);
        sens("barrelEmpty", "no");
        my $r = Gartenbewaesserung_ResumeAfterBarrelEmpty($defs{bw});
        if($r eq "resumed") {
            main::advance(60);
            sens("barrelEmpty", "yes");               # naechster Abbruch
        }
        return $r;
    };

    my @ergebnis;
    push @ergebnis, $wieder->() for(1 .. 4);          # 2, 4, 6 und 8 Stunden

    # Nach vier Runden ist der Lauf 8 h alt - laenger als die Frist von 6.
    ok_true(!!(grep { $_ eq "expired" } @ergebnis),
            "OOO der Lauf verfaellt trotz Anlaeufen alle zwei Stunden (@ergebnis)");
    ok_true(!!(rd("lastCycleAborted") =~ /interrupted run expired/),
            "OOO lastCycleAborted haelt es fest");

    # Gegenprobe: ein FRISCHER Lauf erbt die Uhr nicht.
    my $h2 = build(mains => "off", attr => { wateringPauseInterval => 0,
                                             barrelEmptyResumeMaxAge => 6,
                                             barrelEmptyMaxRefillAttempts => 0 });
    Gartenbewaesserung_SetBarrelLevel($h2, 148, "test", 1);
    Gartenbewaesserung_StartWatering($h2);
    main::advance(60);
    sens("barrelEmpty", "yes");
    main::advance(8 * 3600);                          # alter Lauf waere jetzt hin
    Gartenbewaesserung_SetBarrelLevel($h2, 148, "test", 1);
    sens("barrelEmpty", "no");
    Gartenbewaesserung_StartWatering($h2);            # neuer Zyklus
    main::advance(60);
    sens("barrelEmpty", "yes");
    main::advance(60);
    Gartenbewaesserung_SetBarrelLevel($h2, 148, "test", 1);
    sens("barrelEmpty", "no");
    my $r2 = Gartenbewaesserung_ResumeAfterBarrelEmpty($defs{bw});
    ok_true($r2 ne "expired", "OOO ein frischer Zyklus erbt die alte Uhr nicht (ist: $r2)");
}

scenario("PPP Unproduktiv heisst Anteil der Sollzeit, nicht eine feste Minute (v1.0.95)");
{
    # 13.09.2026: Kreis 2 lief 74 Sekunden von 10,85 geplanten Minuten - 11 %.
    # Das galt als produktiv, setzte den Zaehler der Schleifenbremse zurueck,
    # und die kam nie auf drei.
    #
    # Geprueft wird die Bewertung selbst. Der Weg dorthin (Fass leer ->
    # Nachfuellpause -> Resume) haengt an einem halben Dutzend HELPER-Flags und
    # sagt ueber DIESE Aenderung nichts aus.
    my $h = build();
    # Gegen eine Fassung ohne die Sub darf der Lauf nicht sterben - sonst sagt
    # die Gegenprobe nur "gestorben" statt "diese Zusicherungen werden rot".
    # Fehlt die Sub, gilt die ALTE Regel - die feste Minute. Damit vergleicht die
    # Gegenprobe Verhalten gegen Verhalten und meldet nicht bloss "Sub fehlt".
    my $gibts = defined(&Gartenbewaesserung_RunWasUnproductive) ? 1 : 0;
    my $lauf = sub {
        my ($sekunden, $sollMinuten) = @_;
        $h->{HELPER}{lastWateringStart} = time() - $sekunden;
        if(defined($sollMinuten)) { $h->{HELPER}{lastWateringPlanned} = $sollMinuten }
        else                      { delete $h->{HELPER}{lastWateringPlanned} }
        return $gibts ? Gartenbewaesserung_RunWasUnproductive($h)
                      : (($sekunden < 60) ? 1 : 0);
    };

    is($lauf->(74, 10.85), 1, "PPP 74 s von 10,85 min = 11 % -> unproduktiv");
    is($lauf->(5 * 60, 10), 0, "PPP 5 von 10 min = 50 % -> produktiv");
    is($lauf->(2 * 60, 10), 0, "PPP genau 20 % zaehlt als produktiv");
    is($lauf->(2 * 60 - 1, 10), 1, "PPP eine Sekunde darunter nicht mehr");
    is($lauf->(3 * 60, 20), 1, "PPP 3 von 20 min = 15 % -> unproduktiv (alt: produktiv)");
    is($lauf->(150, 10), 0, "PPP 2,5 von 10 min = 25 % -> produktiv");

    # Strenger stellen wirkt.
    $attr{bw}{barrelEmptyMinRunShare} = 50;
    is($lauf->(5 * 60 - 1, 10), 1, "PPP bei 50 % reicht die halbe Zeit knapp nicht");

    # 0 schaltet die Anteilspruefung ab - zurueck zur festen Minute.
    $attr{bw}{barrelEmptyMinRunShare} = 0;
    is($lauf->(74, 10), 0, "PPP Anteil aus: 74 s gelten wieder als produktiv");
    is($lauf->(30, 10), 1, "PPP Anteil aus: 30 s bleiben unproduktiv");

    # Ohne bekannte Sollzeit ebenso.
    delete $attr{bw}{barrelEmptyMinRunShare};
    is($lauf->(74, undef), 0, "PPP ohne Sollzeit gilt die alte Minute");
    is($lauf->(30, undef), 1, "PPP ohne Sollzeit: 30 s unproduktiv");

    # Und ohne laufenden Anlauf wird gar nicht geurteilt.
    delete $h->{HELPER}{lastWateringStart};
    is($gibts ? Gartenbewaesserung_RunWasUnproductive($h) : 0, 0,
       "PPP kein Anlauf -> kein Urteil");
}

scenario("QQQ Nach einem Abbruch wird der zweite Teil des Laufs gebucht (v1.0.96)");
{
    # Der Gewaechshaus-Lauf vom 18.09.2026, Schritt fuer Schritt:
    #   21:00  Kreis 8 startet, 20 min geplant
    #   21:15  Fass leer nach 15 min   -> watered_today_l 90
    #   21:21  Fass wieder auf Schwimmerhoehe, Kreis laeuft weiter
    #   21:26  fertig nach 4,95 min    -> nochmal 30 l
    # Gebucht waren trotzdem nur 90. drawBooked stand seit dem Leermelden und
    # verschluckte die zweite Buchung; geloescht wurde es nur bei barrelFull,
    # und mit leerem IBC kommt kein volles Fass.
    my $h = build(mains => "on", attr => { %PEKI, barrelFloatLevel => 93.5,
                                           valve3Flow_lpm => 6, valve3Duration => 20,
                                           wateringPauseInterval => 0,
                                           barrelEmptyResumeMaxAge => 0 });
    Gartenbewaesserung_SetBarrelLevel($h, 93.5, "test", 1);
    Gartenbewaesserung_StartCircuit($h, 3);
    main::advance(15 * 60);
    sens("barrelEmpty", "yes");

    my $ersteHaelfte = rd("watered_today_l");
    $ersteHaelfte = 0 if($ersteHaelfte !~ /^\d+(?:\.\d+)?$/);
    ok_true($ersteHaelfte > 0, "QQQ der erste Teil ist gebucht ($ersteHaelfte l)");
    my $flussA = rd("lastWaterFlow");

    # Das Schwimmerventil fuellt nach, die Pause endet auf Schwimmerhoehe und
    # der Kreis laeuft seine Restminuten.
    Gartenbewaesserung_SetBarrelLevel($h, 93.5, "test", 1);
    sens("barrelEmpty", "no");
    main::advance(25 * 60);

    my $gesamt = rd("watered_today_l");
    $gesamt = 0 if($gesamt !~ /^\d+(?:\.\d+)?$/);
    ok_true($gesamt > $ersteHaelfte,
            "QQQ der zweite Teil kommt dazu ($ersteHaelfte -> $gesamt l)");
    ok_true(rd("lastWaterFlow") ne $flussA,
            "QQQ lastWaterFlow zeigt auf das Ende, nicht auf den Abbruch");

    # Gegenprobe: ohne Abbruch bucht ein Lauf unveraendert einmal.
    my $h2 = build(mains => "off", attr => { valve3Flow_lpm => 6, valve3Duration => 5,
                                             wateringPauseInterval => 0 });
    Gartenbewaesserung_SetBarrelLevel($h2, 148, "test", 1);
    Gartenbewaesserung_StartCircuit($h2, 3);
    main::advance(5 * 60 + 30);
    my $glatt = rd("watered_today_l");
    $glatt = 0 if($glatt !~ /^\d+(?:\.\d+)?$/);
    ok_true($glatt >= 28 && $glatt <= 32,
            "QQQ glatter Lauf: 5 min x 6 l/min = 30 l, einmal gebucht (ist: $glatt)");
}

scenario("RRR harvest 0: kein automatisches Sammeln, Hand-Betrieb bleibt (v1.0.97)");
{
    # Fremdwasser: ein volles Fass ist dann allein Grund genug zu ernten
    # (HarvestDue) - der einfachste Weg, die Automatik auszuloesen.
    my $h = build(attr => { harvest => 0 });
    main::readingsSingleUpdate($h, "waterSource", "other", 0);
    sens("barrelFull", "yes");
    main::advance(60);
    is(relay("POWER6"), "OFF", "RRR harvest 0: volles Fass fuellt den IBC NICHT");
    Gartenbewaesserung_CheckRain($h);
    main::advance(60);
    is(relay("POWER6"), "OFF", "RRR harvest 0: auch CheckRain fuellt nicht");

    # Von Hand geht es weiter.
    my $r = Gartenbewaesserung_Set($h, "bw", "startIBCFill") // "";
    main::advance(10);
    is(relay("POWER6"), "ON", "RRR harvest 0: startIBCFill von Hand oeffnet das Ventil");
    Gartenbewaesserung_Set($h, "bw", "stopIBCFill");
    main::advance(10);

    # Manuelles Giessen laeuft, und "Fass leer" wird ausgewertet.
    sens("barrelFull", "no");
    Gartenbewaesserung_SetBarrelLevel($h, 148, "test", 1);
    Gartenbewaesserung_Set($h, "bw", "startCircuit", 3);
    main::advance(30);
    is(relay("POWER3"), "ON", "RRR harvest 0: startCircuit oeffnet Kreis 3");
    sens("barrelEmpty", "yes");
    main::advance(10);
    is(relay("POWER8"), "OFF", "RRR harvest 0: Fass leer stoppt die Pumpe (Sensoren aktiv)");

    # Gegenprobe: mit harvest 1 (Standard) fuellt ein volles Fass wie bisher.
    my $h2 = build();
    main::readingsSingleUpdate($h2, "waterSource", "other", 0);
    sens("barrelFull", "yes");
    main::advance(60);
    is(relay("POWER6"), "ON", "RRR harvest 1: volles Fass fuellt den IBC wie bisher");
}

scenario("SSS Sammel-Ueberwachung ruht bei disable 1 und harvest 0 (v1.0.98)");
{
    my %w = (rainCollectionCheckAmount => 8, rainCollectionCheckDelay => 180);

    # Gegenprobe zuerst: eingeschaltet meldet die Ueberwachung wie bisher.
    my $h = build(attr => { %w });
    main::readingsSingleUpdate($h, "rainSinceFill_mm", "9.22", 0);
    Gartenbewaesserung_CheckRainCollection($h);
    main::advance(181 * 60);
    is(rd("rainCollectionAlert"), "yes", "SSS eingeschaltet: 9,22 mm ohne Fuellung -> Alarm");

    # disable 1: wird gar nicht erst scharf gestellt.
    $h = build(attr => { %w, disable => 1 });
    main::readingsSingleUpdate($h, "rainSinceFill_mm", "9.22", 0);
    Gartenbewaesserung_CheckRainCollection($h);
    ok_true(!$h->{HELPER}{rainCollectionArmed}, "SSS disable 1: Pruefung wird nicht scharf gestellt");
    main::advance(181 * 60);
    ok_true(rd("rainCollectionAlert") ne "yes", "SSS disable 1: kein Alarm");

    # harvest 0: dasselbe.
    $h = build(attr => { %w, harvest => 0 });
    main::readingsSingleUpdate($h, "rainSinceFill_mm", "9.22", 0);
    Gartenbewaesserung_CheckRainCollection($h);
    main::advance(181 * 60);
    ok_true(rd("rainCollectionAlert") ne "yes", "SSS harvest 0: kein Alarm");

    # Scharf gestellt, dann abgeschaltet: der laufende Timer loest nichts aus.
    $h = build(attr => { %w });
    main::readingsSingleUpdate($h, "rainSinceFill_mm", "9.22", 0);
    Gartenbewaesserung_CheckRainCollection($h);
    ok_true(!!$h->{HELPER}{rainCollectionArmed}, "SSS scharf gestellt, solange eingeschaltet");
    $attr{bw}{disable} = 1;
    main::advance(181 * 60);
    ok_true(rd("rainCollectionAlert") ne "yes", "SSS danach disable 1: Ablauf ohne Alarm");
}

print "\n";
printf("%d ok, %d fehlgeschlagen\n", $ok, $fail);
exit($fail ? 1 : 0);
