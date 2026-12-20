pub const DICE: usize = 3;
pub const SLOTS: usize = 6;

/// What one side of a die does. Stored on chain as its discriminant.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
#[repr(u8)]
pub enum Face {
    #[default]
    Blank = 0,
    Sword = 1,
    Magic = 2,
    Shield = 3,
    Heal = 4,
    Poison = 5,
    Bomb = 6,
}

impl Face {
    /// Faces the draft pool can offer.
    pub const DRAFTABLE: [Face; 6] = [
        Face::Sword,
        Face::Magic,
        Face::Shield,
        Face::Heal,
        Face::Poison,
        Face::Bomb,
    ];

    pub fn from_u8(value: u8) -> Face {
        Face::DRAFTABLE
            .into_iter()
            .find(|face| *face as u8 == value)
            .unwrap_or(Face::Blank)
    }
}

/// Unbiased small numbers out of VRF bytes.
pub struct Rng {
    bytes: [u8; 32],
    next: usize,
}

impl Rng {
    pub fn new(bytes: [u8; 32]) -> Self {
        Self { bytes, next: 0 }
    }

    /// A number in `0..bound`. `bound` must be in `1..=255`.
    pub fn below(&mut self, bound: u8) -> u8 {
        let limit = 256 - 256 % bound as u16;

        while self.next < self.bytes.len() {
            let byte = self.bytes[self.next];
            self.next += 1;

            if (byte as u16) < limit {
                return byte % bound;
            }
        }

        // Out of bytes: all rejected, which VRF output practically never does.
        self.bytes[31] % bound
    }
}
