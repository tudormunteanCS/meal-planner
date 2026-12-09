import pandas as pd

df = pd.read_csv('lidl_ingest/orez.csv')

print(f"Mean price per unit:   {df['price_ron'].mean():.2f}")
print(f"Median price per unit: {df['price_ron'].median():.2f}")
print(f"Min price per unit:    {df['price_ron'].min():.2f}")
print(f"Max price per unit:    {df['price_ron'].max():.2f}")
