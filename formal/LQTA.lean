/-! Lax Quotient Trace Algebra: the abstract scheme and its three-mode instance.
Check with `lean LQTA.lean` (Lean 4, no dependencies). -/
namespace LQTA

/-! ## Abstract scheme -/

/-- Flags: a join and an order for which the join is monotone. -/
structure Flags (F : Type) where
  join : F → F → F
  le : F → F → Prop
  le_refl : ∀ a, le a a
  join_mono : ∀ {a a' b b'}, le a a' → le b b' → le (join a b) (join a' b')

structure State (S F G L : Type) where
  sort : S
  flags : F
  depth : Nat
  origin : Option G
  label : L

/-- One operation with its parameters fixed. `patientSort = none` means unary. -/
structure Op (S F G L : Type) where
  agentSort : S
  patientSort : Option S
  outSort : S
  guard : Nat → F → Option F → Bool
  delta : Nat
  contrib : F
  label : L
  default : G

variable {S F G L : Type} [DecidableEq S]
variable (A : Flags F) (compose : G → G → Option G)

def outFlags (o : Op S F G L) (a : State S F G L) : Option (State S F G L) → F
  | none => A.join a.flags o.contrib
  | some p => A.join (A.join a.flags p.flags) o.contrib

def outDepth (o : Op S F G L) (a : State S F G L) : Option (State S F G L) → Nat
  | none => a.depth + o.delta
  | some p => max a.depth p.depth + o.delta

/-- Outer `none`: composition undefined. -/
def outOrigin (x : G) : Option G → Option (Option G)
  | none => some (some x)
  | some y => (compose x y).map some

def apply (k : Nat) (o : Op S F G L) (a : State S F G L) (p : Option (State S F G L)) :
    Option (State S F G L) :=
  if a.sort = o.agentSort ∧ p.map (·.sort) = o.patientSort ∧
      o.guard k a.flags (p.map (·.flags)) = true then
    (outOrigin compose (a.origin.getD o.default) (p.bind (·.origin))).map fun org =>
      ⟨o.outSort, outFlags A o a p, outDepth o a p, org, o.label⟩
  else none

/-- The projection ρₖ together with the sort, so that equality is ≡ₖ. -/
def proj (k : Nat) (x : State S F G L) : State S F G L := { x with depth := min x.depth k }

/-- Theorem A: ≡ₖ is a congruence, definedness included. -/
theorem congruence (k : Nat) (o : Op S F G L) {a a' : State S F G L}
    {p p' : Option (State S F G L)} (ha : proj k a = proj k a')
    (hp : p.map (proj k) = p'.map (proj k)) :
    (apply A compose k o a p).map (proj k) = (apply A compose k o a' p').map (proj k) := by
  obtain ⟨s, f, d, org, l⟩ := a
  obtain ⟨s', f', d', org', l'⟩ := a'
  simp [proj] at ha
  obtain ⟨rfl, rfl, hd, rfl, rfl⟩ := ha
  cases p with
  | none =>
    cases p' with
    | some _ => simp at hp
    | none =>
      have h : min (d + o.delta) k = min (d' + o.delta) k := by omega
      simp only [apply, outFlags, outDepth, Option.map_none, Option.bind_none]
      split <;> simp [Option.map_map, Function.comp_def, proj, h]
  | some q =>
    cases p' with
    | none => simp at hp
    | some q' =>
      obtain ⟨t, g, e, qo, m⟩ := q
      obtain ⟨t', g', e', qo', m'⟩ := q'
      simp [proj] at hp
      obtain ⟨rfl, rfl, he, rfl, rfl⟩ := hp
      have h : min (max d e + o.delta) k = min (max d' e' + o.delta) k := by omega
      simp only [apply, outFlags, outDepth, Option.map_some, Option.bind_some]
      split <;> simp [Option.map_map, Function.comp_def, proj, h]

/-- The lax preorder. -/
def Le (k : Nat) (x y : State S F G L) : Prop :=
  x.sort = y.sort ∧ A.le x.flags y.flags ∧ min x.depth k ≤ min y.depth k

/-- Theorem B for binary operations: they are monotone when the guard is. -/
theorem monotone_binary (k : Nat) (o : Op S F G L) {a a' p p' r r' : State S F G L}
    (ha : Le A k a a') (hp : Le A k p p')
    (hr : apply A compose k o a (some p) = some r)
    (hr' : apply A compose k o a' (some p') = some r') : Le A k r r' := by
  simp only [apply] at hr hr'
  split at hr <;> simp at hr
  split at hr' <;> simp at hr'
  obtain ⟨_, _, rfl⟩ := hr
  obtain ⟨_, _, rfl⟩ := hr'
  refine ⟨rfl, ?_, ?_⟩
  · exact A.join_mono (A.join_mono ha.2.1 hp.2.1) (A.le_refl _)
  · have h1 := ha.2.2
    have h2 := hp.2.2
    simp only [outDepth]
    omega

/-- Theorem B for unary operations. -/
theorem monotone_unary (k : Nat) (o : Op S F G L) {a a' r r' : State S F G L}
    (ha : Le A k a a')
    (hr : apply A compose k o a none = some r)
    (hr' : apply A compose k o a' none = some r') : Le A k r r' := by
  simp only [apply] at hr hr'
  split at hr <;> simp [outOrigin] at hr
  split at hr' <;> simp [outOrigin] at hr'
  subst hr hr'
  refine ⟨rfl, ?_, ?_⟩
  · exact A.join_mono ha.2.1 (A.le_refl _)
  · have h := ha.2.2
    simp only [outDepth]
    omega

/-! ## Instance: three modes -/

inductive Mode | S | K | O
  deriving DecidableEq

structure Bits where
  collapsed : Bool
  oo : Bool
  sk : Bool
  shifted : Bool
  deriving DecidableEq

def bits : Flags Bits where
  join a b := ⟨a.collapsed || b.collapsed, a.oo || b.oo, a.sk || b.sk, a.shifted || b.shifted⟩
  le a b := (a.collapsed → b.collapsed) ∧ (a.oo → b.oo) ∧ (a.sk → b.sk) ∧ (a.shifted → b.shifted)
  le_refl _ := ⟨id, id, id, id⟩
  join_mono := by
    intro a a' b b' h1 h2
    simp only [Bool.or_eq_true]
    exact ⟨Or.imp h1.1 h2.1, Or.imp h1.2.1 h2.2.1, Or.imp h1.2.2.1 h2.2.2.1,
      Or.imp h1.2.2.2 h2.2.2.2⟩

/-- Origins as free binary trees: an ideal, collision-free digest. -/
inductive Tree
  | atom (name : String)
  | comp (left right : Tree)
  deriving DecidableEq

def tree (x y : Tree) : Option Tree := some (.comp x y)

abbrev St := State Mode Bits Tree String
abbrev Operation := Op Mode Bits Tree String

def none' : Bits := ⟨false, false, false, false⟩

def copyGen : Operation :=
  ⟨.S, some .S, .K, fun _ _ _ => true, 0, { none' with sk := true }, "S->K", .atom "S->K"⟩
def kappa : Operation :=
  ⟨.K, none, .O, fun _ _ _ => true, 1, { none' with collapsed := true }, "KAPPA", .atom "KAPPA"⟩
def lift (explicit : Bool) : Operation :=
  ⟨.S, none, .O, fun _ a _ => a.sk || explicit, 1, { none' with collapsed := true, sk := true },
    "LIFT", .atom "LIFT"⟩
def composeOO : Operation :=
  ⟨.O, some .O, .O, fun _ _ _ => true, 0, { none' with oo := true }, "O->O", .atom "O->O"⟩
def react : Operation :=
  ⟨.S, some .O, .S, fun k _ p => decide (0 < k) && (p.map (·.collapsed)).getD false, 0,
    { none' with collapsed := true }, "REACT", .atom "REACT"⟩

/-- Proposition 3: collapse of a copy is laxly below composition of lifts. -/
theorem lax_commutation (k : Nat) (e : Bool) (a p c l r x y : St)
    (hc : apply bits tree k copyGen a (some p) = some c)
    (hl : apply bits tree k kappa c none = some l)
    (hx : apply bits tree k (lift e) a none = some x)
    (hy : apply bits tree k (lift e) p none = some y)
    (hr : apply bits tree k composeOO x (some y) = some r) : Le bits k l r := by
  simp only [apply] at hc hl hx hy hr
  split at hc <;> simp [outOrigin, tree] at hc
  obtain ⟨org, _, hc⟩ := hc
  subst hc
  split at hl <;> simp [outOrigin] at hl
  split at hx <;> simp [outOrigin] at hx
  split at hy <;> simp [outOrigin] at hy
  subst hl hx hy
  split at hr <;> simp [outOrigin, tree] at hr
  subst hr
  refine ⟨rfl, ?_, ?_⟩
  · simp [bits, outFlags, kappa, lift, composeOO, copyGen, none']
  · simp only [outDepth, kappa, lift, composeOO, copyGen]
    omega

def atomO (name : String) : St := ⟨.O, none', 0, some (.atom name), "O->O"⟩

/-- Composition of two states, falling back to the first one if undefined. -/
def ooc (k : Nat) (x y : St) : St := (apply bits tree k composeOO x (some y)).getD x

/-- AP witness. -/
theorem polar_asymmetry (k : Nat) :
    proj k (ooc k (atomO "A") (atomO "B")) ≠ proj k (ooc k (atomO "B") (atomO "A")) := by
  simp [ooc, apply, atomO, composeOO, outOrigin, tree, proj]

/-- NA witness. -/
theorem non_associativity (k : Nat) :
    proj k (ooc k (ooc k (atomO "A") (atomO "B")) (atomO "C")) ≠
      proj k (ooc k (atomO "A") (ooc k (atomO "B") (atomO "C"))) := by
  simp [ooc, apply, atomO, composeOO, outOrigin, tree, proj]

/-! ## Depth threshold -/

/-- If `k ≥ τ`, states with equal saturated depth agree on the warning. -/
theorem threshold_sound {k τ d e : Nat} (hk : τ ≤ k) (h : min d k = min e k) :
    τ ≤ d ↔ τ ≤ e := by omega

/-- If `k < τ`, depths `k` and `τ` are equivalent but disagree. -/
theorem threshold_necessary {k τ : Nat} (hk : k < τ) :
    min k k = min τ k ∧ ¬ τ ≤ k ∧ τ ≤ τ := by omega

/-- Depths that differ below `τ` are separated after some number of deepening steps. -/
theorem threshold_separates {τ d e : Nat} (h : min d τ < min e τ) :
    ∃ n, ¬ τ ≤ d + n ∧ τ ≤ e + n := ⟨τ - e, by omega, by omega⟩

#print axioms threshold_sound
#print axioms threshold_necessary
#print axioms threshold_separates
#print axioms congruence
#print axioms monotone_binary
#print axioms monotone_unary
#print axioms lax_commutation
#print axioms polar_asymmetry
#print axioms non_associativity

end LQTA
