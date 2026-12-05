from pathlib import Path
import shutil

# Substitui pelos caminhos das tuas pastas de reports
PASTAS_REPORTS = [
    Path("./Checkov_Reports"),
    Path("./Kics_Reports"),
    Path("./Trivy_Reports"),
    Path("./Returns"),
]


def limpar_pastas(pastas: list[Path]) -> None:
    for pasta in pastas:
        if not pasta.exists():
            print(f"[AVISO] A pasta não existe (ignorada): {pasta}")
            continue

        if not pasta.is_dir():
            print(f"[AVISO] Não é uma pasta (ignorado): {pasta}")
            continue

        removidos = 0
        for item in pasta.iterdir():
            if item.is_dir():
                shutil.rmtree(item)
            else:
                item.unlink()
            removidos += 1

        print(f"[OK] {pasta}: {removidos} item(ns) removido(s).")


if __name__ == "__main__":
    limpar_pastas(PASTAS_REPORTS)