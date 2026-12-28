import { Types } from 'mongoose';
import { AppError } from '../../common/errors/app-error.js';
import type { PortfolioRecord } from '../../database/repositories/portfolio.repository.js';
import { createRepositories } from '../../database/repositories/index.js';
import type { DatabaseConnection } from '../../infrastructure/database/database-connection.js';
import type { ObjectStorage } from '../../infrastructure/storage/object-storage.js';
import { normalizeAssessmentList, type AssessmentList } from './assessment-list.js';
import {
  normalizeCreativeTitles,
  normalizeTemplateOverrides,
  upgradeTemplateOverrides,
  type CreativeTitles,
  type PortfolioTemplateOverride,
} from './portfolio-template.js';
import {
  PortfolioGeneratorService,
  type PortfolioExportInfo,
} from './portfolio-generator.service.js';

export interface PortfolioInput {
  readonly fullName: string;
  readonly yearAndSection: string;
  readonly schedule: string;
  readonly instructorName: string;
  readonly course: string;
  readonly courseCode: string;
  readonly semesterAndYear: string;
  readonly creativeTitles?: CreativeTitles;
  readonly templateOverrides?: PortfolioTemplateOverride | null;
  readonly assessmentList?: AssessmentList;
}

export type PortfolioPatch = Readonly<Partial<PortfolioInput>>;

export interface PublicPortfolio extends PortfolioInput {
  readonly id: string;
  readonly createdAt: string;
  readonly updatedAt: string;
}

const FIELD_LIMITS = {
  fullName: 200,
  yearAndSection: 100,
  schedule: 200,
  instructorName: 200,
  course: 200,
  courseCode: 100,
  semesterAndYear: 100,
} as const;

const REQUIRED_FIELDS = new Set<keyof PortfolioInput>([
  'fullName',
  'yearAndSection',
  'schedule',
  'instructorName',
  'course',
  'courseCode',
  'semesterAndYear',
]);

const NOT_FOUND = new AppError(
  404,
  'PORTFOLIO_NOT_FOUND',
  'The requested portfolio was not found.',
);

function normalizeField(key: keyof typeof FIELD_LIMITS, value: string): string {
  const normalized = value.trim();
  if (REQUIRED_FIELDS.has(key) && normalized.length === 0) {
    throw new AppError(400, 'VALIDATION_ERROR', 'The request is invalid.', {
      [key]: ['must contain at least one non-whitespace character'],
    });
  }
  if (normalized.length > FIELD_LIMITS[key]) {
    throw new AppError(400, 'VALIDATION_ERROR', 'The request is invalid.', {
      [key]: [`must contain at most ${FIELD_LIMITS[key]} characters`],
    });
  }
  return normalized;
}

export function normalizePortfolioInput(input: PortfolioInput): PortfolioInput {
  return {
    fullName: normalizeField('fullName', input.fullName),
    yearAndSection: normalizeField('yearAndSection', input.yearAndSection),
    schedule: normalizeField('schedule', input.schedule),
    instructorName: normalizeField('instructorName', input.instructorName),
    course: normalizeField('course', input.course),
    courseCode: normalizeField('courseCode', input.courseCode),
    semesterAndYear: normalizeField('semesterAndYear', input.semesterAndYear),
    ...(input.creativeTitles === undefined ? {} : { creativeTitles: normalizeCreativeTitles(input.creativeTitles) }),
    ...(input.templateOverrides === undefined ? {} : { templateOverrides: normalizeTemplateOverrides(input.templateOverrides) }),
    ...(input.assessmentList === undefined ? {} : { assessmentList: normalizeAssessmentList(input.assessmentList) }),
  };
}

function normalizePatch(input: PortfolioPatch): PortfolioPatch {
  const normalized: Partial<Record<keyof typeof FIELD_LIMITS, string>> & {
    creativeTitles?: CreativeTitles;
    templateOverrides?: PortfolioTemplateOverride | null;
    assessmentList?: AssessmentList;
  } = {};
  for (const [key, value] of Object.entries(input)) {
    if (key === 'creativeTitles') normalized.creativeTitles = normalizeCreativeTitles(value);
    else if (key === 'templateOverrides') normalized.templateOverrides = normalizeTemplateOverrides(value);
    else if (key === 'assessmentList') normalized.assessmentList = normalizeAssessmentList(value);
    else if (Object.hasOwn(FIELD_LIMITS, key) && typeof value === 'string') {
      normalized[key as keyof typeof FIELD_LIMITS] = normalizeField(key as keyof typeof FIELD_LIMITS, value);
    }
    else throw new AppError(400, 'VALIDATION_ERROR', 'The request is invalid.');
  }
  return normalized as PortfolioPatch;
}

function publicPortfolio(portfolio: PortfolioRecord): PublicPortfolio {
  return {
    id: portfolio._id.toString(),
    fullName: portfolio.fullName,
    yearAndSection: portfolio.yearAndSection,
    schedule: portfolio.schedule,
    instructorName: portfolio.instructorName,
    course: portfolio.course,
    courseCode: portfolio.courseCode,
    semesterAndYear: portfolio.semesterAndYear,
    ...(portfolio.creativeTitles === undefined ? {} : { creativeTitles: portfolio.creativeTitles }),
    ...(portfolio.templateOverrides === undefined ? {} : { templateOverrides: portfolio.templateOverrides && upgradeTemplateOverrides(portfolio.templateOverrides) }),
    ...(portfolio.assessmentList?.length ? { assessmentList: portfolio.assessmentList } : {}),
    createdAt: portfolio.createdAt.toISOString(),
    updatedAt: portfolio.updatedAt.toISOString(),
  };
}

function sanitizedStudentFileName(fullName: string): string {
  let student = fullName
    .replace(/[^a-zA-Z0-9_-]+/g, '_')
    .replace(/_+/g, '_')
    .replace(/^_+|_+$/g, '');
  if (student.length === 0) student = 'Student';
  if (student.length > 60) student = student.slice(0, 60);
  return `GradPort_${student}_Portfolio.pdf`;
}

export class PortfolioService {
  constructor(
    private readonly database: DatabaseConnection,
    private readonly storage?: ObjectStorage,
  ) {}

  async exportDocx(ownerId: Types.ObjectId, input: PortfolioInput): Promise<{ fileName: string; bytes: Buffer }> {
    if (!this.storage) throw new AppError(503, 'STORAGE_UNAVAILABLE', 'Storage is unavailable for portfolio export.');
    const info = normalizePortfolioInput(input);
    const bytes = await new PortfolioGeneratorService(this.database, this.storage).generate(ownerId, info, 'docx');
    return { fileName: sanitizedStudentFileName(info.fullName).replace(/\.pdf$/, '.docx'), bytes };
  }

  async exportPdf(
    ownerId: Types.ObjectId,
    target: { portfolioId: string } | PortfolioInput,
  ): Promise<{ fileName: string; pdfBytes: Buffer }> {
    if (this.storage === undefined) {
      throw new AppError(503, 'STORAGE_UNAVAILABLE', 'Storage is unavailable for portfolio export.');
    }
    let info: PortfolioExportInfo;
    if ('portfolioId' in target) {
      const stored = await this.get(ownerId, target.portfolioId);
      // Legacy incomplete records remain readable/editable, but cannot produce
      // a new artifact until the student supplies all title-page facts.
      info = normalizePortfolioInput(stored);
    } else {
      info = normalizePortfolioInput(target);
    }
    const generator = new PortfolioGeneratorService(this.database, this.storage);
    const pdfBytes = await generator.generate(ownerId, info);
    const fileName = sanitizedStudentFileName(info.fullName);
    return { fileName, pdfBytes };
  }

  async create(ownerId: Types.ObjectId, input: PortfolioInput): Promise<PublicPortfolio> {
    const created = await this.repositories().portfolios.create({
      ownerId,
      ...normalizePortfolioInput(input),
    });
    return publicPortfolio(created);
  }

  async list(ownerId: Types.ObjectId): Promise<readonly PublicPortfolio[]> {
    const portfolios = await this.repositories().portfolios.listForOwner(ownerId);
    return portfolios.map(publicPortfolio);
  }

  async get(ownerId: Types.ObjectId, portfolioId: string): Promise<PublicPortfolio> {
    const portfolio = await this.repositories().portfolios.findByIdForOwner(
      ownerId,
      new Types.ObjectId(portfolioId),
    );
    if (portfolio === null) throw NOT_FOUND;
    return publicPortfolio(portfolio);
  }

  async update(
    ownerId: Types.ObjectId,
    portfolioId: string,
    input: PortfolioPatch,
  ): Promise<PublicPortfolio> {
    const portfolio = await this.repositories().portfolios.updateByIdForOwner(
      ownerId,
      new Types.ObjectId(portfolioId),
      normalizePatch(input),
    );
    if (portfolio === null) throw NOT_FOUND;
    return publicPortfolio(portfolio);
  }

  async delete(ownerId: Types.ObjectId, portfolioId: string): Promise<void> {
    const deleted = await this.repositories().portfolios.deleteByIdForOwner(
      ownerId,
      new Types.ObjectId(portfolioId),
    );
    if (!deleted) throw NOT_FOUND;
  }

  private repositories() {
    const connection = this.database.mongooseConnection;
    if (this.database.status !== 'connected' || connection === undefined) {
      throw new AppError(
        503,
        'PORTFOLIO_UNAVAILABLE',
        'Portfolios are temporarily unavailable. Please try again.',
      );
    }
    return createRepositories(connection);
  }
}
