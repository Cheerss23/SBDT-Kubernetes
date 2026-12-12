"""Machine Learning inference module using RandomForestClassifier on the Iris dataset."""

from functools import lru_cache

from sklearn.datasets import load_iris
from sklearn.ensemble import RandomForestClassifier


@lru_cache(maxsize=1)
def get_model():
    """Train and cache the Random Forest classifier on first invocation."""
    dataset = load_iris()
    model = RandomForestClassifier(n_estimators=100, random_state=42)
    model.fit(dataset.data, dataset.target)
    return model, dataset.target_names


def predict(features: list[float]) -> str:
    """Predict the Iris species class name from [sepal_len, sepal_wid, petal_len, petal_wid]."""
    model, target_names = get_model()
    return str(target_names[int(model.predict([features])[0])])
