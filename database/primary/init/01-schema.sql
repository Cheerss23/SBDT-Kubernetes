CREATE TABLE IF NOT EXISTS inference_history (
    id SERIAL PRIMARY KEY,
    input_data JSONB NOT NULL,
    predicted_class VARCHAR(64) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
