"""Troca o wallpaper no manifest.json.

Muda SÓ a linha "version" e o item de assets com localName "wallpaper.jpg", por troca de
texto: o resto do arquivo (bloco farol, popups, espaçamento) fica byte a byte igual.

  --imagem ARQUIVO      arte nova: confere, converte para JPG 1920x1080 e grava em images/
  --existente CAMINHO   volta para uma imagem que já está no repositório (images/x.jpg)
"""
import argparse, hashlib, io, json, re, sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

LARGURA, ALTURA = 1920, 1080
BRASILIA = timezone(timedelta(hours=-3))
MAX_BYTES = 15 * 1024 * 1024
MAX_PIXELS = 50_000_000
TOLERANCIA = 0.02  # diferença máxima de proporção em relação a 16:9


class Recusado(Exception):
    pass


def converter(dados: bytes) -> bytes:
    from PIL import Image, ImageCms, ImageOps
    Image.MAX_IMAGE_PIXELS = None  # o limite é conferido abaixo, antes de decodificar
    if len(dados) > MAX_BYTES:
        raise Recusado("a imagem passa de 15 MB")
    try:
        img = Image.open(io.BytesIO(dados), formats=("JPEG", "PNG"))
        if img.width * img.height > MAX_PIXELS:
            raise Recusado(f"a imagem é grande demais ({img.width}x{img.height})")
        icc = img.info.get("icc_profile")
        img.load()
        img = ImageOps.exif_transpose(img)
    except Recusado:
        raise
    except Exception as e:
        raise Recusado("o arquivo não é um JPG ou PNG válido") from e
    if img.width < LARGURA or img.height < ALTURA:
        raise Recusado(f"a imagem tem {img.width}x{img.height}; o mínimo é {LARGURA}x{ALTURA}")
    if abs((img.width / img.height) / (LARGURA / ALTURA) - 1) > TOLERANCIA:
        raise Recusado(f"a imagem tem {img.width}x{img.height}; a proporção precisa ser 16:9 "
                       f"(ex.: {LARGURA}x{ALTURA}), senão a arte sairia cortada")
    if icc and img.mode in ("RGB", "CMYK"):
        try:
            img = ImageCms.profileToProfile(img, ImageCms.ImageCmsProfile(io.BytesIO(icc)),
                                            ImageCms.createProfile("sRGB"), outputMode="RGB")
        except ImageCms.PyCMSError:
            pass  # perfil de cor inválido: segue com a conversão simples
    if img.mode != "RGB":
        rgba = img.convert("RGBA")
        img = Image.new("RGB", rgba.size, "white")
        img.paste(rgba, mask=rgba.getchannel("A"))
    if img.size != (LARGURA, ALTURA):
        img = img.resize((LARGURA, ALTURA), Image.Resampling.LANCZOS)
    img.info.clear()
    saida = io.BytesIO()
    img.save(saida, "JPEG", quality=92, optimize=True)
    return saida.getvalue()


def proxima_versao(atual: str, hoje: datetime) -> str:
    partes = atual.split(".")
    if len(partes) != 4 or not all(p.isdigit() for p in partes):
        raise Recusado(f"versão do manifest em formato inesperado: {atual}")
    if (hoje.year, hoje.month, hoje.day) > tuple(int(p) for p in partes[:3]):
        return f"{hoje:%Y.%m.%d}.01"
    partes[3] = str(int(partes[3]) + 1).zfill(len(partes[3]))
    return ".".join(partes)


def trocar(texto: str, caminho: str, sha: str, versao: str) -> str:
    novo, n = re.subn(r'(?m)^(  "version": ")[^"]*(",)', lambda m: m[1] + versao + m[2], texto)
    if n != 1:
        raise Recusado('não achei uma única linha "version" no manifest')
    blocos = [m for m in re.finditer(r"\{[^{}]*\}", novo)
              if re.search(r'"localName":\s*"wallpaper\.jpg"', m[0])]
    if len(blocos) != 1:
        raise Recusado("não achei um único item wallpaper.jpg no manifest")
    b = blocos[0]
    item, n1 = re.subn(r'("repoPath":\s*")[^"]*(")', lambda m: m[1] + caminho + m[2], b[0])
    item, n2 = re.subn(r'("sha256":\s*")[^"]*(")', lambda m: m[1] + sha + m[2], item)
    if (n1, n2) != (1, 1):
        raise Recusado("item wallpaper.jpg do manifest em formato inesperado")
    novo = novo[:b.start()] + item + novo[b.end():]

    # Conferência: fora a versão e esse item, nada pode ter mudado.
    esperado = json.loads(texto)
    esperado["version"] = versao
    for a in esperado["assets"]:
        if a["localName"] == "wallpaper.jpg":
            a["repoPath"], a["sha256"] = caminho, sha
    if json.loads(novo) != esperado:
        raise Recusado("o manifest mudaria fora do wallpaper; nada foi publicado")
    return novo


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--repo", type=Path, required=True)
    g = p.add_mutually_exclusive_group(required=True)
    g.add_argument("--imagem", type=Path)
    g.add_argument("--existente")
    a = p.parse_args()
    agora = datetime.now(BRASILIA)
    try:
        if a.existente:
            if not re.fullmatch(r"images/[A-Za-z0-9_-]+\.jpg", a.existente):
                raise Recusado("informe a imagem como images/nome.jpg")
            caminho = a.existente
            if not (a.repo / caminho).is_file():
                raise Recusado(f"{caminho} não existe no repositório")
            jpg = (a.repo / caminho).read_bytes()
        else:
            jpg = converter(a.imagem.read_bytes())
            # Nome com o hash: conteúdo novo sempre tem endereço novo, sem cache antigo do CDN.
            caminho = f"images/wallpaper-{agora:%Y-%m-%d}-{hashlib.sha256(jpg).hexdigest()[:8]}.jpg"
        sha = hashlib.sha256(jpg).hexdigest().upper()
        arq = a.repo / "manifest.json"
        texto = arq.read_bytes().decode("utf-8")
        vivo = json.loads(texto)
        if any(x["localName"] == "wallpaper.jpg" and x["sha256"].upper() == sha for x in vivo["assets"]):
            print("Esta imagem já é a atual; nada a publicar.")
            return 0
        versao = proxima_versao(vivo["version"], agora)
        novo = trocar(texto, caminho, sha, versao)
        (a.repo / caminho).write_bytes(jpg)
        arq.write_bytes(novo.encode("utf-8"))
    except Recusado as e:
        print(f"::error title=Wallpaper recusado::{e}")
        return 1
    print(f"Manifest {versao}: {caminho} ({len(jpg) // 1024} KB, sha256 {sha})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
