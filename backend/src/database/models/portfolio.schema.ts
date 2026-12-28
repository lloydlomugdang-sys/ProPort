import { Schema, type Types } from 'mongoose';
import type { AssessmentList } from '../../modules/portfolios/assessment-list.js';
import type { PortfolioTemplateOverride } from '../../modules/portfolios/portfolio-template.js';

export interface Portfolio {
  ownerId: Types.ObjectId;
  fullName: string;
  yearAndSection: string;
  schedule: string;
  instructorName: string;
  course: string;
  courseCode: string;
  semesterAndYear: string;
  creativeTitles?: Record<string, string>;
  templateOverrides?: PortfolioTemplateOverride | null;
  /** Typed assessments per year level and course; validated in the portfolio service. */
  assessmentList?: AssessmentList;
  createdAt: Date;
  updatedAt: Date;
}

export const portfolioSchema = new Schema<Portfolio>(
  {
    ownerId: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    fullName: { type: String, required: true, trim: true, minlength: 1, maxlength: 200 },
    yearAndSection: {
      type: String,
      required: true,
      trim: true,
      minlength: 1,
      maxlength: 100,
    },
    schedule: { type: String, required: true, trim: true, minlength: 1, maxlength: 200 },
    instructorName: {
      type: String,
      required: true,
      trim: true,
      minlength: 1,
      maxlength: 200,
    },
    course: { type: String, trim: true, maxlength: 200, default: '' },
    courseCode: { type: String, trim: true, maxlength: 100, default: '' },
    creativeTitles: { type: Map, of: { type: String, trim: true, maxlength: 200 }, default: undefined },
    templateOverrides: {
      type: new Schema(
        {
          designVersion: { type: Number },
          includeTableOfContents: { type: Boolean },
          includeSectionHeaders: { type: Boolean },
          sections: {
            type: [new Schema(
              {
                key: { type: String, required: true },
                label: { type: String, maxlength: 120 },
                order: { type: Number, min: 0 },
                enabled: { type: Boolean },
                generateCreativeTitle: { type: Boolean },
              },
              { _id: false },
            )],
            // Without this Mongoose stores [] when only other overrides are saved.
            default: undefined,
          },
          titlePage: {
            type: new Schema(
              {
                title: { type: String, maxlength: 120 },
                subtitle: { type: String, maxlength: 120 },
                institution: { type: String, maxlength: 120 },
                showProgram: { type: Boolean },
                showSeal: { type: Boolean },
                fields: {
                  type: [new Schema(
                    {
                      key: { type: String, required: true },
                      label: { type: String, maxlength: 80 },
                      order: { type: Number, min: 0 },
                      enabled: { type: Boolean },
                    },
                    { _id: false },
                  )],
                  default: undefined,
                },
              },
              { _id: false },
            ),
            default: undefined,
          },
          typography: {
            type: new Schema(
              {
                fontFamily: { type: String },
                fontSize: { type: Number },
                lineSpacing: { type: String },
              },
              { _id: false },
            ),
            default: undefined,
          },
          collegeReport: {
            type: new Schema(
              {
                sections: {
                  type: [new Schema(
                    { id: { type: String, required: true }, enabled: { type: Boolean }, prompt: { type: String, maxlength: 500 } },
                    { _id: false },
                  )],
                  default: undefined,
                },
                questions: {
                  type: [new Schema(
                    { key: { type: String, required: true }, enabled: { type: Boolean }, text: { type: String, maxlength: 500 } },
                    { _id: false },
                  )],
                  default: undefined,
                },
              },
              { _id: false },
            ),
            default: undefined,
          },
        },
        { _id: false },
      ),
      default: undefined,
    },
    assessmentList: {
      type: [new Schema(
        {
          yearLevel: { type: Number, required: true, min: 1, max: 4 },
          courses: {
            type: [new Schema(
              { name: { type: String, required: true, maxlength: 200 }, assessments: { type: [String], required: true } },
              { _id: false },
            )],
            required: true,
          },
        },
        { _id: false },
      )],
      default: undefined,
    },
    semesterAndYear: {
      type: String,
      trim: true,
      maxlength: 100,
      default: '',
    },
  },
  { strict: 'throw', timestamps: true, versionKey: false },
);

portfolioSchema.index(
  { ownerId: 1, updatedAt: -1 },
  { name: 'idx_portfolios_owner_updated' },
);
