// Byakko - Diagnostic readout (default F8)
//
// This exists because of the specific way mods in this area fail. Attack speed on melee has
// three traps stacked on top of each other, and all three produce the same symptom, the mod
// appears to do nothing, with no error anywhere:
//
//   1. There are two attack-speed stats. gamedataStatType.AttackSpeed is what the melee hit
//      executor reads; AttacksPerSecond is what the inventory screen prints. Editing one and
//      reading the other looks like a working change that does nothing.
//   2. Vanilla caps melee attack speed at 200%. Everything past the cap still displays on
//      perks, cyberware and weapons, and does nothing at all. A built Reflexes character can
//      already be at the cap, so a mod can test perfectly on a fresh save and be completely
//      inert on a real one.
//   3. Arm cyberware has a long-standing vanilla bug where it does not scale with attack
//      speed. If that is live on the installed patch, the number moves and the swing does
//      not, and no amount of raising it will help.
//
// Guessing which of those is in play costs a launch cycle each time. Printing the actual
// numbers off the actual equipped blades costs a keypress. The readout reports what the game
// says right now, including when the honest answer is that the data layer did not land.

public func BYKShowDiagnostics(game: GameInstance, sys: ref<ByakkoSystem>) -> Void {
  let lines = BYKBuildDiagnostics(game, sys);
  BYKShowMessage(game, lines, 12.0);
  // Also to the log, where it can be copied into a bug report and read without a 12-second
  // limit. The log is the useful copy; the on-screen one is for a quick look mid-fight.
  BYKLog.Info(n"Diag", lines);
}

func BYKBuildDiagnostics(game: GameInstance, sys: ref<ByakkoSystem>) -> String {
  // Named for the mod, not for the default profile. The banner used to read "Byakko <version>",
  // which is also the name of one of the seventeen profiles, so a player running Gwynbleidd on
  // their Gorilla Arms read the first line of the readout as the mod telling them the Byakko
  // profile was active. Byakko stays as the internal prefix everywhere in the source; what the
  // player is shown is the mod.
  let out = s"Iconic Arms \(ByakkoVersion())\n";
  if !BYKModSettingsPresent() {
    out += "Mod Settings not installed: running on defaults, no menu.\n";
  }

  if !BYKEnabled() {
    return out + "Mod is switched off in settings.";
  }

  // The gate is REPORTED here and never allowed to end the readout.
  //
  // This used to print one line naming the refusing check and then return. That is a diagnostic
  // that refuses to diagnose, and it fails at the exact moment it is most needed: when a gate is
  // misfiring, the thing a player needs is everything else on this screen, and what they got was
  // three lines and a dead end.
  //
  // It has now bitten twice. S1 was UI_System.IsInMenu reading true during gameplay, which stood
  // the whole mod down. Then a pause check did the same thing, because world time pauses for the
  // inventory, the map, crafting, the cyberware screen and more, and any mod leaving a pause
  // reason registered pins it true. Both times the readout's response was to go quiet.
  //
  // Everything below is safe to run regardless. The settled lookup checks the player and the
  // weapon's IsAttached rather than the gate, the stats system is null-guarded, and nothing here
  // writes anything.
  let reason = BYKWorldStableReason(game);
  if reason != BYKStableOk() {
    out += s"GATE: standing down, \(BYKStableReasonText(reason)).\n";
    out += "Timed effects are held until this clears. Everything below is still live.\n";
    out += "If you are in normal gameplay and see this, that check is misfiring. Please report this line.\n";
  }
  if BYKTimePaused(game) {
    // Said plainly, and said as information. Pause used to be part of the gate and is not any
    // more, because a paused game is not a streaming hazard and the check was costing players
    // the entire mod.
    out += "World time is paused. That is fine and does not stop anything.\n";
  }
  let stats = GameInstance.GetStatsSystem(game);
  let player = GetPlayer(game);
  if !IsDefined(stats) || !IsDefined(player) {
    return out + "Stats system or player not available.";
  }

  // ---- The arm in hand --------------------------------------------------
  //
  // Either cyberarm. This used the Mantis-only lookup, so with Gorilla Arms deployed it fell
  // straight through to "No Mantis Blades found in the arms slot" and reported nothing at all,
  // while the mod was in fact running profiles, abilities and both timed windows on them. A
  // diagnostic that denies a working feature is worse than no diagnostic, and this is the
  // second time that exact shape of bug has shipped here.
  let weapon = BYKEquippedArmSettled(game);
  if !IsDefined(weapon) {
    // Say exactly what the game reports. The common case is an arm installed but not drawn,
    // which looks identical to a player and reads as the mod not supporting their cyberware.
    let active = GameObject.GetActiveWeapon(player);
    if IsDefined(active) {
      out += s"In hand: \(BYKDescribeItem(active.GetItemID()))\n";
    } else {
      out += "In hand: nothing\n";
    }
    let installed = BYKInstalledArmItem(game);
    if ItemID.IsValid(installed) {
      let kindName = BYKArmKindName(BYKArmKind(installed));
      out += s"Arms cyberware: \(BYKDescribeItem(installed))\n";
      out += s"\n\(kindName) ARE installed and supported, they are just not drawn.\n";
      out += "Deploy them and press again. The mod only acts while they are out.\n";
    } else {
      let arms = EquipmentSystem.GetData(player).GetActiveItem(gamedataEquipmentArea.ArmsCW);
      out += s"Arms cyberware: \(BYKDescribeItem(arms))\n";
      out += "\nNo Mantis Blades or Gorilla Arms found in the arms slot.\n";
    }
    return out;
  }
  let armKind = BYKArmKind(weapon.GetItemID());
  out += s"In hand: \(BYKArmKindName(armKind)) - \(BYKDescribeItem(weapon.GetItemID()))\n";

  // The active profile, named on the second line and not buried.
  //
  // A player reported setting their Gorilla Arms to Gwynbleidd, reading the banner, and coming
  // away unsure which profile was live. The banner said "Byakko", which is both the mod's
  // internal name and one of the seventeen profiles, and the profile section sat far enough down
  // the readout to be missed. Two different things were called Byakko on one screen. The banner
  // now names the mod, and the profile is stated immediately under what is in hand, so the two
  // questions a player actually has are answered in the first three lines.
  if IsDefined(sys) {
    let topSlot = armKind == BYKArmMantis() ? sys.GetMantisSlot() : sys.GetGorillaSlot();
    if IsDefined(topSlot) && IsDefined(topSlot.Profile()) {
      out += s"Profile: \(topSlot.Profile().name)\n";
    } else {
      out += "Profile: none set for this arm\n";
    }
    // What the WEAPON says it is carrying from us, which is the line that makes stacking visible.
    //
    // Three releases chased a stacking bug that no readout could show, because every number here
    // came from the mod's own bookkeeping, and the mod's own bookkeeping was the thing that had
    // gone wrong. This reads the record kept on the weapon instead. If the count is larger than
    // the profile has modifiers, effects have stacked, and that is now a keypress to see rather
    // than something a player has to infer from their reach growing.
    out += s"On the arm: \(BYKStampedCount(weapon)) modifier(s) recorded";
    if BYKStampedProfile(weapon) != EnumInt(EBYKProfile.None) {
      out += s" for profile id \(BYKStampedProfile(weapon))";
    }
    out += "\n";
    // Whether the thing that record depends on actually works. See BYKStampSelfTest.
    out += s"Arm memory: \(BYKStampSelfTest(weapon))\n";

    // And the live numbers for the two stats players have watched climb, next to what one
    // application of this profile should give. If the live figure is a multiple of the expected
    // one, effects have stacked, and this says so without anyone having to pace out their reach.
    if IsDefined(topSlot) && IsDefined(topSlot.Profile()) {
      let wantRange = 0.0;
      let wantBleed = 0.0;
      for m in topSlot.Profile().mods {
        if IsDefined(m) {
          if Equals(m.stat, gamedataStatType.Range) {
            wantRange += m.value;
          }
          if Equals(m.stat, gamedataStatType.BleedingApplicationRate) {
            wantBleed += m.value;
          }
        }
      }
      out += s"Stack check: Range \(stats.GetStatValue(BYKWeaponStatsId(weapon), gamedataStatType.Range)) live";
      out += s", profile adds \(wantRange)\n";
      out += s"             Bleed \(stats.GetStatValue(BYKWeaponStatsId(weapon), gamedataStatType.BleedingApplicationRate)) live";
      out += s", profile adds \(wantBleed)\n";
    }
  }

  let sid = BYKWeaponStatsId(weapon);
  let speed = stats.GetStatValue(sid, gamedataStatType.AttackSpeed);
  let perSec = stats.GetStatValue(sid, gamedataStatType.AttacksPerSecond);
  let pSpeed = stats.GetStatValue(Cast<StatsObjectID>(player.GetEntityID()), gamedataStatType.AttackSpeed);

  out += s"Arm AttackSpeed:        \(speed)\n";
  out += s"Arm AttacksPerSecond:   \(perSec)   (what the inventory shows)\n";
  out += s"Player AttackSpeed:     \(pSpeed)\n";

  // Trap 2. Report it rather than trying to be clever about it: the cap is enforced by the
  // game, not here, so the only useful thing this mod can do is say when it is being hit.
  if speed > BYKConfig.VanillaMeleeSpeedCap() {
    out += s"\nAbove the vanilla \(BYKConfig.VanillaMeleeSpeedCap()) melee clamp.\n";
    out += "Without a cap-raising mod the excess is discarded.\n";
  }

  // The animation ceiling, and whether it is currently holding anything back. Worth printing
  // because its whole job is to stop the blades reaching a speed where the light-attack chain
  // stops alternating arms, and a player who has raised it wants to see that they did.
  let ceiling = BYKSpeedCeiling();
  if ceiling <= 0.0 {
    out += "\nAnimation ceiling: off. Same-arm slashing in long combos is expected.\n";
  } else {
    out += s"\nAnimation ceiling: \(ceiling)\n";
    if speed >= ceiling - 0.01 {
      out += "  At the ceiling. The burst will not push speed any higher.\n";
    }
  }

  // ---- Did the data layer land? -----------------------------------------
  //
  // Every line below is a stat the YAML is supposed to have moved. If one reads 0 with Mantis
  // Blades equipped, the data layer did not apply: a TweakXL load error, or another mod
  // replacing the same array. Worth knowing before blaming the feel.
  //
  // Said out loud for Gorilla Arms, because the YAML only appends to the 41 Mantis Blade
  // records and touches no Gorilla record at all. Everything Gorilla Arms get is applied at
  // runtime by the profile system, so these lines reading 0 there is correct and expected. The
  // readout now says so, since an unexplained column of zeroes is exactly how someone concludes
  // a working mod is broken.
  out += "\nData layer (byakko-baseline.yaml):\n";
  if armKind == BYKArmGorilla() {
    out += "  Mantis Blades only. Zeroes below are expected on Gorilla Arms.\n";
  }
  // Range and CanWeaponIgnoreArmor, not EffectiveRange and ArmorPenetrationBonus. Those two are
  // real stat types that no melee weapon reads, which is why the mod's reach and armour
  // penetration did nothing from 0.1.0 to 1.4.0 while every compile passed. This readout kept
  // printing the dead pair after the data layer was corrected, so it reported 0 for two stats
  // that were working and would have sent anyone checking it straight back to the wrong answer.
  out += s"  Range           \(stats.GetStatValue(sid, gamedataStatType.Range))\n";
  out += s"  CanMeleeLeap    \(stats.GetStatValue(sid, gamedataStatType.CanMeleeLeap))\n";
  out += s"  BleedRate       \(stats.GetStatValue(sid, gamedataStatType.BleedingApplicationRate))\n";
  out += s"  IgnoreArmor     \(stats.GetStatValue(sid, gamedataStatType.CanWeaponIgnoreArmor))\n";
  out += s"  IgnoreStamPen   \(stats.GetStatValue(sid, gamedataStatType.CanIgnoreWeaponStaminaPenaties))\n";
  out += s"  InfiniteCombo   \(stats.GetStatValue(sid, gamedataStatType.CanWeaponInfinitlyCombo))   (1 only during a burst)\n";

  // ---- The profile on this arm -------------------------------------------
  //
  // Names the weapon, says whether its numbers came from the game or were approximated, and
  // says what is not included. A player comparing against a wiki deserves to know which of
  // those they are looking at before they report a number as wrong.
  if IsDefined(sys) {
    let slot = armKind == BYKArmMantis() ? sys.GetMantisSlot() : sys.GetGorillaSlot();
    out += "
Profile: ";
    if IsDefined(slot) && IsDefined(slot.Profile()) {
      let prof = slot.Profile();
      out += s"\(prof.name)
";
      out += s"  source     \(prof.source)
";
      // Which of the two stat sources is actually in use, which the fidelity field alone no
      // longer answers: a profile marked Authored still reports "read from the game" when the
      // resolver found real modifiers on that weapon's iconic mod.
      if slot.StatsFromGame() {
        out += "  values     read from the game's own data
";
      } else {
        out += s"  values     \(BYKProfileFidelityName(prof.fidelity)) (nothing found to read)
";
      }
      if prof.condition != BYKCondNone() {
        out += s"  condition  \(BYKProfileConditionName(prof.condition)), currently ";
        out += slot.ConditionApplied() ? "APPLIED
" : "not applied
";
      }
      let pkgN = slot.PackageCount();
      if pkgN > 0 {
        out += s"  abilities  \(pkgN) real package(s) transplanted onto the arm
";
      } else {
        if !BYKPackagesEnabled() {
          out += "  abilities  transplanting is switched off in settings
";
        } else {
          out += "  abilities  none found on this weapon; its effects are reimplemented
";
        }
      }
      if NotEquals(prof.note, "") {
        out += s"  note       \(prof.note)
";
      }
    } else {
      out += "none
";
    }
  }

  // ---- Conditions the iconic effects key off -----------------------------
  //
  // Printed because a conditional effect that never seems to fire is otherwise impossible to
  // tell apart from a condition that is never read as true.
  out += "
Conditions:
";
  out += "  Optical Camo    ";
  out += BYKCamoActive(game) ? "ACTIVE" : "off";
  out += s"   (charge \(BYKCamoCharge(game)))
";
  out += "  Sandevistan     ";
  out += BYKSandevistanActive(game) ? "ACTIVE
" : "off
";

  // ---- What this mod currently has applied ------------------------------
  //
  // The leak test in the test plan compares the numbers above against a recorded baseline.
  // These two lines say whether anything of ours is attached right now, which turns "the
  // number looks high" into either "yes, a burst is live" or "no, and it should not be".
  if IsDefined(sys) {
    let baseline = sys.GetBaseline();
    if IsDefined(baseline) {
      out += "\nResting lift applied: ";
      out += baseline.IsApplied() ? "yes\n" : "no\n";
    }
    // Headroom, printed because a burst that reports itself armed while giving nothing is
    // indistinguishable from a burst that never fired. If this reads none, the burst has no
    // room left under the ceiling and raising burstMult will change nothing. It is also the
    // number to watch when checking whether a transplanted ability stacks across re-equips:
    // holster and redraw a few times and see whether it drains.
    let ceil2 = BYKSpeedCeiling();
    if ceil2 > 0.0 {
      let room = ceil2 - speed;
      if room <= 0.01 {
        out += s"Speed headroom: none (at or over the \(ceil2) ceiling)\n";
      } else {
        out += s"Speed headroom: \(room) under the \(ceil2) ceiling\n";
      }
    }
    let burst = sys.GetBurst();
    if IsDefined(burst) && burst.IsActive() {
      out += s"Kill burst LIVE: \(burst.GetRemaining(game))s left, \(burst.GetKills()) kill(s) chained";
      out += burst.HasPlayerMod() ? ", mirrored onto V.\n" : ".\n";
    } else {
      out += "Kill burst idle. Kill something with the arm you have out.\n";
    }
    let dash = sys.GetDash();
    if IsDefined(dash) && dash.IsActive() {
      out += s"Dash combo LIVE: \(dash.GetRemaining(game))s left, \(dash.GetDashes()) dash(es) chained.\n";
    } else {
      out += "Dash combo idle. Dash or dodge with a cyberarm out.\n";
    }
    // Only mentioned when a profile actually asks for it. Every profile but the Cleaver leaves
    // this permanently idle, and a line that never changes is noise in a readout.
    let bleed = sys.GetBleed();
    if IsDefined(bleed) && bleed.IsActive() {
      out += s"Bleed window LIVE: \(bleed.GetRemaining(game))s left, \(bleed.GetHits()) hit(s) on a bleeding target.\n";
    } else {
      if sys.WantsBleedSignal() {
        out += "Bleed window idle. Hit something that is already bleeding.\n";
      }
    }
    // Gorilla Arms carry CanWeaponInfinitlyCombo and CanWeaponDash in their own record, so the
    // combo flag is redundant on them. Said here rather than leaving a player to wonder why the
    // same setting feels different on the two arms.
    if armKind == BYKArmGorilla() {
      out += "  Gorilla Arms already combo infinitely, so the window only adds speed there.\n";
    }
  }

  return out;
}
