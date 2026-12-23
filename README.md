# Artificial Life

Simulador de vida artificial 3D: uma IA autônoma (Nova) habita um quarto virtual,
toma decisões próprias, aprende e persiste memórias entre sessões.

## Stack

- **Godot 4.8** — mundo 3D, corpo, necessidades, memória (GDScript)
- **Ollama** — cérebro (`qwen2.5:3b` por padrão), via HTTP local
- **JSON** — dados de configuração e persistência (`user://data/`)

## Como rodar

1. Inicie o Ollama e baixe o modelo:
   ```
   ollama serve
   ollama pull qwen2.5:3b
   ```
2. Abra o projeto no Godot ou rode headless:
   ```
   ./Godot_v4.8-stable_win64_console.exe
   ```

Sem Ollama o projeto ainda roda: a agente usa um sistema de decisão local
(fallback) baseado nas necessidades mais urgentes.

> Nota: o projeto usa `http://127.0.0.1:11434` (não `localhost`) porque em
> algumas máquinas Windows o `localhost` resolve para IPv6 e a conexão trava.

## Arquitetura

```
Ollama (cérebro)  <--HTTP-->  OllamaClient (autoload "Ollama")
                                      |
Agent (corpo+orquestração) --> Needs / Memory / Researcher
        |                              |
   World Engine (quarto 3D)      Database (autoload, JSON em user://data/)
```

- O cérebro **nunca** é chamado por frame — só em gatilhos: fim de ação,
  heartbeat quando livre, necessidade crítica.
- Ações disponíveis em `data/actions.json`; personalidade em `data/personality.json`;
  parâmetros em `data/agent_config.json`.

## Verificação headless

```
./Godot_v4.8-stable_win64_console.exe --headless --check-only --quit
./Godot_v4.8-stable_win64_console.exe --headless --quit-after 600
```
