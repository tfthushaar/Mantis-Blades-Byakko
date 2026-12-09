// Byakko - Resting attack speed
//
// The on-kill burst is the point of the mod, but a burst off a slow baseline still feels
// slow between kills. The Byakko sits at 2.1 attacks per second; stock Mantis Blades do not.
// This file closes that gap while the blades are equipped.
//
// ---------------------------------------------------------------------------
// Why this is script and not a line of YAML
//
// Two reasons. It sets a target value rather than adding a fixed bonus, so the current
// value has to be read before the difference can be applied, and TweakXL cannot read
// anything. It also wants to be tunable from the settings menu without a restart, and a
// data edit is baked in at load time.
//
// ---------------------------------------------------------------------------
// The compounding trap
//
// Reading the stat to work out the gap would read a value that already includes the last
// modifier this file applied. Add the difference again and the stat climbs every time it is
// evaluated, which is the same permanent-stacking failure the burst is built to avoid, just
// slower. So the order is always: remove ours, read, apply the new difference. Never read
// first.

public class BYKBaselineState {
  private let m_targetEntity: EntityID;
  private let m_mod: ref<gameStatModifierData>;
  private let m_appliedTarget: Float;   // the target that produced m_mod

  // Is a modifier currently applied? Read by the diagnostic.
  public func IsApplied() -> Bool {
    return IsDefined(this.m_mod);
  }

  // The resting target actually being aimed for: the setting, clamped to the guard rail and
  // then held under the animation-safe ceiling.
  //
  // One function, used by both Apply and NeedsWork. When those two computed it separately,
  // clamping in one and not the other made them disagree permanently, and NeedsWork would
  // then report work outstanding on every single tick forever.
  public func ResolvedTarget() -> Float {
    let settings = BYKSettings();
    let target = BYKConfig.RestingAttackSpeedDefault();
    if IsDefined(settings) {
      target = ClampF(settings.restingAttackSpeed, 0.0, BYKConfig.MaxRestingAttackSpeed());
    }
    let ceiling = BYKSpeedCeiling();
    if ceiling > 0.0 && target > ceiling {
      return ceiling;
    }
    return target;
  }

  // Bring the equipped blades up to the configured resting attack speed.
  //
  // Safe to call repeatedly, which is how it tracks a perk, a level or a cyberware change
  // that moves the underlying number. Callers must not call it while a burst is live; see
  // the note in BYKBaselineEvaluate.
  public func Apply(game: GameInstance, weapon: wref<WeaponObject>) -> Void {
    let settings = BYKSettings();
    let enabled = true;
    if IsDefined(settings) {
      enabled = settings.restingSpeedEnabled;
    }
    if !enabled {
      this.Clear(game);
      return;
    }
    let target = this.ResolvedTarget();

    let stats = GameInstance.GetStatsSystem(game);
    if !IsDefined(stats) {
      return;
    }
    let entity = weapon.GetEntityID();
    let sid = BYKWeaponStatsId(weapon);

    // Take our own contribution off before reading, so what comes back is the arm without us.
    // This is the line that stops the value compounding.
    //
    // Removed from the entity it was actually applied to, which is the stored one, NOT the weapon
    // now in hand. Those differ more often than it looks: upgrading a cyberarm produces a new
    // item and a new entity, and so does swapping Mantis Blades for a different pair.
    //
    // This used to remove only when the two matched, on the comment "that weapon is gone and took
    // the modifier with it". Same false premise as everywhere else in this mod's history, and here
    // it had a second symptom on top of the leak: after an upgrade the lift was dropped rather
    // than moved, the new arm's own speed already met the target, so nothing was applied and the
    // player's attack speed visibly fell.
    //
    // Removal needs nothing from the entity, so there is no reason to ask whether it matches.
    if IsDefined(this.m_mod) {
      stats.RemoveModifier(Cast<StatsObjectID>(this.m_targetEntity), this.m_mod);
      this.m_mod = null;
    }

    let base = stats.GetStatValue(sid, gamedataStatType.AttackSpeed);
    let delta = target - base;

    // Only ever speed the blades up. If the player has built past the target, or another mod
    // has, leave their number alone rather than dragging it back down to ours.
    if delta <= 0.001 {
      this.m_targetEntity = entity;
      this.m_appliedTarget = target;
      BYKLog.Verbose(n"Data", s"Resting speed already \(base) (target \(target)); nothing applied.");
      return;
    }

    let mod = RPGManager.CreateStatModifier(gamedataStatType.AttackSpeed, gameStatModifierType.Additive, delta);
    if IsDefined(mod) {
      stats.AddModifier(sid, mod);
      this.m_mod = mod;
      this.m_targetEntity = entity;
      this.m_appliedTarget = target;
      BYKLog.Info(n"Data", s"Resting speed \(base) -> \(target) (+\(delta)).");
    }
  }

  // Remove our contribution.
  //
  // No attachment check, for the reason set out at length on BYKModSet.Clear: holstering a
  // cyberarm detaches its weapon without destroying it, so an IsAttached guard here turned every
  // holster into a leaked modifier and every redraw into a second copy. Removal is a keyed erase
  // in the stats system and needs nothing from the entity.
  //
  // Forget remains for session boundaries, where no native call may happen.
  public func Clear(game: GameInstance) -> Void {
    if IsDefined(this.m_mod) {
      let stats = GameInstance.GetStatsSystem(game);
      if IsDefined(stats) {
        stats.RemoveModifier(Cast<StatsObjectID>(this.m_targetEntity), this.m_mod);
      }
    }
    this.Forget();
  }

  // Drop the handle without touching the stats system or the entity registry. For loads,
  // respawns and teardown, where the weapon it was applied to has already been destroyed.
  // See the longer note on BYKBurstState.Forget.
  public func Forget() -> Void {
    this.m_mod = null;
    this.m_targetEntity = BYKNoEntity();
    this.m_appliedTarget = 0.0;
  }

  // Does this need re-evaluating? True when the blades changed, when the target moved
  // (the player dragged the slider), or when nothing has been applied yet.
  public func NeedsWork(game: GameInstance, weapon: wref<WeaponObject>) -> Bool {
    let settings = BYKSettings();
    if IsDefined(settings) && !settings.restingSpeedEnabled {
      return IsDefined(this.m_mod);
    }
    if !BYKSameEntity(this.m_targetEntity, weapon.GetEntityID()) {
      return true;
    }
    // Same resolution Apply uses, ceiling included, so the two cannot disagree.
    return AbsF(this.ResolvedTarget() - this.m_appliedTarget) > 0.001;
  }
}

// Keep the resting baseline current. Called from the system's slow tick, which has already
// established that the world is stable.
//
// Returns whether the blades were in hand, which is what the caller uses to decide how soon
// to run the next tick.
//
// Skipped entirely while a burst is live: the burst puts a multiplier on the same stat, so a
// read taken now would come back inflated and the computed difference would be wrong. The
// window is seconds long and the next tick after it closes puts this right.
public func BYKBaselineEvaluate(game: GameInstance, baseline: ref<BYKBaselineState>, burst: ref<BYKBurstState>) -> Bool {
  if !IsDefined(baseline) {
    return false;
  }
  if !BYKEnabled() {
    baseline.Clear(game);
    return false;
  }
  // Either cyberarm, not only Mantis Blades.
  //
  // This was BYKEquippedMantisSettled, which resolves Cyb_MantisBlades and nothing else, so
  // Gorilla Arms never received the resting lift at all while still receiving profiles,
  // abilities and both timed windows. That inconsistency was invisible from outside: the arm
  // just felt slower than the blades for no stated reason.
  let weapon = BYKEquippedArmSettled(game);
  if !IsDefined(weapon) {
    // Arm not out. Nothing to keep current, and the modifier, if any, went with the
    // weapon entity when it was put away.
    baseline.Clear(game);
    return false;
  }
  if IsDefined(burst) && burst.IsActive() {
    return true;   // blades are in hand, just not a good moment to measure
  }
  if baseline.NeedsWork(game, weapon) {
    baseline.Apply(game, weapon);
  }
  return true;
}
