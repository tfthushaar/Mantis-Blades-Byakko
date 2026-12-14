// Byakko - A tracked set of stat modifiers
//
// The burst proved out a contract for applying stat modifiers without leaking them. Every
// feature from here on needs the same contract over a variable number of modifiers rather than
// a fixed two or three, so it lives in one place.
//
// The contract, unchanged from the burst:
//
//   - Every modifier that goes on is remembered by its handle, so it can come back off.
//   - Nothing is WRITTEN to an entity that is not currently attached, because a streaming or
//     dying entity is what a write would crash on.
//   - REMOVAL asks nothing about the entity. It is a lookup and erase in the stats system's own
//     table, keyed by StatsObjectID, and a stale id simply removes nothing.
//
//     This line used to say removal followed the same attachment rule as writing, and that it
//     was safe to drop handles because "the modifiers die with the entity". Both halves were
//     false for a cyberarm: holstering detaches the weapon without destroying it, the stats
//     object outlives the attachment, and the modifiers stayed applied while the handles were
//     thrown away. See the note on Clear.
//   - Clear touches the stats system. Forget does not. Across a load or a teardown the world
//     those modifiers lived on has already gone, so Forget is the correct call and Clear would
//     be a native world query during exactly the window to avoid.
//   - A set belongs to one entity. Applying to a different entity clears first, because the
//     handles from the old one are no longer removable from the new one.
//
// Why an array and not a few named fields: a profile carries however many modifiers the iconic
// it came from carries. The risk an array adds is a partial release, so there is exactly one
// place that empties it and it always empties all of it.

public class BYKModSet {
  private let m_entity: EntityID;
  private let m_mods: array<ref<gameStatModifierData>>;

  public func IsEmpty() -> Bool {
    return ArraySize(this.m_mods) == 0;
  }

  public func Count() -> Int32 {
    return ArraySize(this.m_mods);
  }

  public func Entity() -> EntityID {
    return this.m_entity;
  }

  // The handles, so an owner can record them somewhere with a longer life than this set.
  // See Combat/WeaponStamp.reds for why that matters.
  public func Handles() -> array<ref<gameStatModifierData>> {
    return this.m_mods;
  }

  // Is this set attached to this entity? False for an empty set, so a caller cannot mistake
  // "nothing applied" for "applied to the thing you asked about".
  public func IsOn(entity: EntityID) -> Bool {
    if ArraySize(this.m_mods) == 0 {
      return false;
    }
    return BYKSameEntity(this.m_entity, entity);
  }

  // Add one modifier and remember it. Returns whether it landed.
  //
  // The caller passes the entity so this can refuse to mix two entities in one set, which is
  // the one way an array of handles could end up unremovable.
  public func Add(game: GameInstance, entity: EntityID, statType: gamedataStatType,
                  modType: gameStatModifierType, value: Float) -> Bool {
    if !EntityID.IsDefined(entity) {
      return false;
    }
    if ArraySize(this.m_mods) > 0 && !BYKSameEntity(this.m_entity, entity) {
      // Refuse rather than silently orphan what is already held. A caller that wants to move
      // to a new entity clears first; that is its decision, not this one's.
      BYKLog.Warn(n"Mods", "Refused to mix two entities in one modifier set.");
      return false;
    }
    let stats = GameInstance.GetStatsSystem(game);
    if !IsDefined(stats) {
      return false;
    }
    let mod = RPGManager.CreateStatModifier(statType, modType, value);
    if !IsDefined(mod) {
      return false;
    }
    stats.AddModifier(Cast<StatsObjectID>(entity), mod);
    ArrayPush(this.m_mods, mod);
    this.m_entity = entity;
    // Logged at Info, not Verbose, because the default log level is Info and this is the line that
    // would have shown a double apply three releases ago. The entity hash is here so two applies
    // to the same arm can be told from one apply each to two arms.
    BYKLog.Info(n"Mods", s"+ \(EnumValueToString("gamedataStatType", Cast<Int64>(EnumInt(statType)))) \(value) on entity \(EntityID.GetHash(entity)), set now holds \(ArraySize(this.m_mods))");
    return true;
  }

  // Add a modifier, holding anything that touches attack speed under the animation ceiling.
  //
  // Profiles are allowed to carry attack speed and combo stats, because several iconics are
  // defined by exactly those. What they are not allowed to do is bypass the ceiling: the
  // light-attack chain stops alternating arms past it, which shipped as a bug once already.
  // So every speed modifier from any source goes through the same clamp the burst uses.
  public func AddClamped(game: GameInstance, entity: EntityID, statType: gamedataStatType,
                         modType: gameStatModifierType, value: Float) -> Bool {
    if !Equals(statType, gamedataStatType.AttackSpeed) {
      return this.Add(game, entity, statType, modType, value);
    }
    let stats = GameInstance.GetStatsSystem(game);
    if !IsDefined(stats) {
      return false;
    }
    let current = stats.GetStatValue(Cast<StatsObjectID>(entity), gamedataStatType.AttackSpeed);
    if Equals(modType, gameStatModifierType.Multiplier) {
      let applied = BYKClampMultToCeiling(current, value);
      if applied <= 1.001 {
        return false;   // no headroom, and a modifier of 1.0 only costs a removal later
      }
      return this.Add(game, entity, statType, modType, applied);
    }
    // Additive: allow only as much as fits under the ceiling.
    let ceiling = BYKSpeedCeiling();
    let room = value;
    if ceiling > 0.0 {
      room = MinF(value, ceiling - current);
    }
    if room <= 0.001 {
      return false;
    }
    return this.Add(game, entity, statType, modType, room);
  }

  // Take everything back off.
  //
  // ---------------------------------------------------------------------------
  // This used to check BYKEntityAlive first, and that check was the worst bug this mod has had
  //
  // That predicate (now BYKEntityAttached) ends in obj.IsAttached(). Holstering a cyberarm detaches
// its weapon object
  // without destroying it, and the stats object outlives the attachment. So on every holster
  // this function found "not alive", skipped every RemoveModifier, and fell through to Forget,
  // which drops the handles and leaves the modifiers applied. Redrawing then found an empty set,
  // concluded nothing was applied, and applied the whole profile again.
  //
  // One swap, one extra copy. Players reported reach growing without limit, bleed pinned at
  // 100%, and attack speed drifting, all of it surviving until a save reload rebuilt the world.
  //
  // The mistake was conflating two different questions behind one predicate:
  //
  //   "is this entity safe to WRITE to"   needs IsAttached, because a streaming or dying entity
  //                                       is what the write would crash on
  //   "can I take back a modifier I put on"   needs nothing at all
  //
  // StatsSystem.RemoveModifier takes a StatsObjectID and returns Bool. It is a lookup and erase
  // in the stats system's own table; it never dereferences the entity. The game's own
  // playerWeaponHandler removes recoil, sway and spread modifiers from a bare weapon id with no
  // attachment check and no registry lookup, repeatedly, which is the same thing this does.
  //
  // So removal asks nothing about the entity now. A stale id removes nothing and returns false,
  // which is exactly the outcome the old guard was trying to produce and got wrong.
  //
  // Forget remains for the session boundaries, where no native call may happen at all.
  public func Clear(game: GameInstance) -> Void {
    if ArraySize(this.m_mods) > 0 {
      let stats = GameInstance.GetStatsSystem(game);
      if IsDefined(stats) {
        let sid = Cast<StatsObjectID>(this.m_entity);
        for mod in this.m_mods {
          if IsDefined(mod) {
            stats.RemoveModifier(sid, mod);
          }
        }
        BYKLog.Info(n"Mods", s"- removed \(ArraySize(this.m_mods)) from entity \(EntityID.GetHash(this.m_entity))");
      }
    }
    this.Forget();
  }

  // Drop every handle without touching the stats system or the entity registry. For loads,
  // respawns and teardown. Using this while the target is still alive would orphan the
  // modifiers, so it is only ever called where the world is on its way out.
  public func Forget() -> Void {
    ArrayClear(this.m_mods);
    this.m_entity = BYKNoEntity();
  }
}

// ---------------------------------------------------------------------------
// Removing stacked copies without needing to have tracked them
//
// Four releases tried to fix profile stats stacking by keeping a better record of what had been
// applied. Every one of them failed, and the Dec 13 log says why plainly: three applies in a row
// to the same arm, and the "took N earlier effects back off" line never printed once, so the
// record was empty every time. Whatever was already on that arm was unreachable.
//
// The mistake was treating this as a bookkeeping problem. It is not. The stats system already
// knows what is on a weapon, and it will tell you:
//
//   1. `RemoveModifier` matches by VALUE, not by handle. The game's own sniperNest removes a
//      modifier by constructing a fresh one with the same stat, type and value and handing that
//      over, never keeping the original.
//   2. `RemoveModifier` returns Bool.
//
// Put those together and no record is needed. To take off every copy of a modifier, construct an
// equivalent and remove it until the system says there are none left. The authority is the stats
// system itself, which cannot go out of step with itself.
//
// This runs before applying anything, for exactly the modifiers about to be applied, so an arm
// carrying nine stacked copies of Range +1 from older builds is cleaned on the next equip. It also
// heals saves that are already stacked, which no previous fix could do.
//
// Bounded, because an API returning true forever would otherwise spin. The cap is generous enough
// to clear realistic stacking in one pass, and anything beyond it clears over the next few equips.
//
// One limitation, stated rather than papered over: the sweep matches the value it is given, so it
// cannot clear a copy that was applied at a DIFFERENT value than the one about to go on. That only
// affects attack speed, the one stat AddClamped may reduce before applying, and no iconic's own
// stat block carries attack speed. The stats that were actually reported stacking, reach and bleed,
// are additive and applied verbatim, so they match exactly. Attack speed is covered instead by the
// resting lift, which removes its own modifier and re-reads the live value before every apply, so
// it converges on the right number from any starting point.
public func BYKMaxSweepPerStat() -> Int32 = 12

// Take off up to BYKMaxSweepPerStat copies of one modifier, by value. Returns how many went.
//
// Only ever called with a stat, type and value this mod is itself about to apply, so the worst
// case if another mod happens to hold a byte-identical modifier is that one of theirs is removed
// and re-applied on its own next tick. That is a bounded, self-correcting cost, and it is worth
// paying to end a bug that has otherwise survived four attempts.
public func BYKSweepStat(game: GameInstance, entity: EntityID, statType: gamedataStatType,
                         modType: gameStatModifierType, value: Float) -> Int32 {
  if !EntityID.IsDefined(entity) {
    return 0;
  }
  let stats = GameInstance.GetStatsSystem(game);
  if !IsDefined(stats) {
    return 0;
  }
  let sid = Cast<StatsObjectID>(entity);
  let removed = 0;
  while removed < BYKMaxSweepPerStat() {
    let probe = RPGManager.CreateStatModifier(statType, modType, value);
    if !IsDefined(probe) {
      return removed;
    }
    if !stats.RemoveModifier(sid, probe) {
      return removed;   // the system says there are none left
    }
    removed += 1;
  }
  return removed;
}
