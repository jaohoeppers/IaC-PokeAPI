-- Criação da tabela de pokemons
CREATE TABLE IF NOT EXISTS pokemons (
    id INT PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    base_experience INT,
    height INT,
    weight INT,
    hp INT,
    attack INT,
    defense INT,
    special_attack INT,
    special_defense INT,
    speed INT,
    primary_type VARCHAR(50),
    secondary_type VARCHAR(50),
    sprite_url VARCHAR(255),
    species_name VARCHAR(100),
    saved_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);